'use strict';
const C=require('./institute_catalog'), L=require('./institute_business_logic');
const A=require('./account_security');
// All mutations are authenticated, bounded and owner scoped. Never accepts an
// ownerUid, role, entitlement, or payment-success assertion from an app.
module.exports=function register({onCall,HttpsError,opts,db,requireOwner,failValidation}){
  const api={},err=(code,msg)=>new HttpsError(code,msg);
  const root=uid=>db.collection('users').doc(uid);
  const col=(uid,n)=>root(uid).collection(n);
  const entitlement=uid=>col(uid,'erp_subscription').doc('entitlement');
  const pilot=process.env.ERP_FIREBASE_PROJECT_ID==='edumanage-testing'||process.env.GCLOUD_PROJECT==='demo-edumanage';
  const getPlan=async(tx,uid)=>L.planFor((await tx.get(entitlement(uid))).data(),Date.now(),pilot);
  const guard=uid=>col(uid,'roll_counters').doc('allocation');
  const opRef=(uid,op,id)=>col(uid,'erp_meta').doc(op+'_'+id);
  const reqId=v=>{if(!L.requestId(v))throw err('invalid-argument','Invalid request ID.');return v;};
  const activeYear=c=>{if(!c.academicYear)throw err('failed-precondition','Set the active academic year first.');return c.academicYear;};
  const idem=(snap,signature)=>{
    if(!snap.exists)return null;
    if(snap.data().signature!==signature)throw err('already-exists','This request was already used for different data.');
    return snap.data().result;
  };
  const bounded=async(tx,uid)=>{
    const s=await tx.get(col(uid,'students').limit(5001));
    if(s.size>5000)throw err('resource-exhausted','Roster exceeds the safe bulk-operation limit.');
    return s.docs.map(d=>({...d.data(),id:d.id}));
  };
  api.eduGetInstituteSettings=onCall(opts,async req=>{
    const uid=await requireOwner(req);
    return C.load(db,uid);
  });
  api.eduSaveInstituteSettings=onCall(opts,async req=>{
    const uid=await requireOwner(req),v=req.data??{};
    return db.runTransaction(async tx=>{
      const r=C.ref(db,uid),old=C.catalog((await tx.get(r)).data());
      const next=failValidation(()=>{
        const classes=C.append(old.classes,v.classes??[]),subjects=C.append(old.subjects,v.subjects??[]);
        const academicYear=v.academicYear??old.academicYear;
        if(academicYear!==null&&!C.yearValid(academicYear))throw Error('Use an academic year like 2026-2027.');
        const logo=Object.hasOwn(v,'logo')?C.logoValue(v.logo):old.logo;
        return {classes,subjects,academicYear,logo};
      });
      tx.set(r,{...next,updatedAt:new Date()});
      return next;
    });
  });
  api.eduGetSubscription=onCall(opts,async req=>{
    const uid=await requireOwner(req);
    const [sub,request]=await Promise.all([entitlement(uid).get(),col(uid,'erp_subscription').doc('request').get()]);
    return {current:L.planFor(sub.data(),Date.now(),pilot),
      plans:Object.entries(L.plans).filter(([k])=>k!=='pilot').map(([id,p])=>({id,...p})),
      pending:request.data()?.status==='pending'?request.data().plan:null,
      mode:'manual-review',paymentsEnabled:false};
  });
  api.eduRequestSubscription=onCall(opts,async req=>{
    const uid=await requireOwner(req),plan=req.data?.plan;
    if(!['starter','pro'].includes(plan))throw err('invalid-argument','Choose a paid plan.');
    await col(uid,'erp_subscription').doc('request').set({plan,status:'pending',requestedAt:new Date()});
    return {requested:true}; // no payment and no entitlement change
  });
  api.eduImportStudents=onCall(opts,async req=>{
    const uid=await requireOwner(req),v=req.data??{},id=reqId(v.requestId);
    const signature=L.signatures(v.rows??[]),op=opRef(uid,'import',id);
    return db.runTransaction(async tx=>{
      const previous=idem(await tx.get(op),signature);if(previous)return previous;
      const [g,config,plan,existing]=await Promise.all([tx.get(guard(uid)),tx.get(C.ref(db,uid)),getPlan(tx,uid),bounded(tx,uid)]);
      const cat=C.catalog(config.data());
      if(existing.length+(Array.isArray(v.rows)?v.rows.length:0)>5000)throw err('resource-exhausted','Roster exceeds the safe bulk-operation limit.');
      const result=failValidation(()=>L.buildImport(v.rows,existing,g.data(),cat,plan.importRows));
      const refs=result.rows.map(()=>col(uid,'students').doc());
      result.rows.forEach((row,i)=>tx.create(refs[i],{...row,studentId:refs[i].id,userId:uid,createdAt:new Date()}));
      tx.set(guard(uid),{lastRollByClass:result.counters,revision:Number(g.data()?.revision??0)+1,updatedAt:new Date()},{merge:true});
      const done={imported:result.rows.length,ids:refs.map(r=>r.id)};
      tx.create(op,{signature,result:done,createdAt:new Date()});return done;
    });
  });
  api.eduPromoteStudents=onCall(opts,async req=>{
    const uid=await requireOwner(req),v=req.data??{},id=reqId(v.requestId);
    const signature=L.signatures([v.ids,v.from,v.to,v.year]),op=opRef(uid,'promotion',id);
    return db.runTransaction(async tx=>{
      const previous=idem(await tx.get(op),signature);if(previous)return previous;
      const [g,config,plan,existing]=await Promise.all([tx.get(guard(uid)),tx.get(C.ref(db,uid)),getPlan(tx,uid),bounded(tx,uid)]);
      if(!plan.promotion)throw err('permission-denied','Bulk promotion requires Starter or Pro.');
      const cat=C.catalog(config.data());
      const result=failValidation(()=>L.buildPromote(v.ids,v.from,v.to,v.year,existing,g.data(),cat));
      result.rows.forEach(row=>tx.update(col(uid,'students').doc(row.id),{class:row.class,roll:row.roll,academicYear:row.academicYear,promotedAt:new Date()}));
      tx.set(guard(uid),{lastRollByClass:result.counters,revision:Number(g.data()?.revision??0)+1,updatedAt:new Date()},{merge:true});
      const done={promoted:result.rows.length};
      tx.create(op,{signature,result:done,changes:result.rows,createdAt:new Date()});return done;
    });
  });
  api.eduListAdmissions=onCall(opts,async req=>{
    const uid=await requireOwner(req),s=await col(uid,'erp_admissions').orderBy('createdAt','desc').limit(200).get();
    return {rows:s.docs.map(d=>{const a=d.data();return {id:d.id,name:a.name,parent:a.parent,phone:a.phone,class:a.class,academicYear:a.academicYear,note:a.note,status:a.status,studentId:a.studentId??null,createdAt:a.createdAt?.toMillis?.()??null};})};
  });
  api.eduSaveAdmission=onCall(opts,async req=>{
    const uid=await requireOwner(req),v=req.data??{},id=reqId(v.requestId);
    const cat=await C.load(db,uid);
    const input=failValidation(()=>{
      if(!cat.classes.includes(v.class))throw Error('Select an existing batch.');
      return {name:L.name(v.name),parent:L.name(v.parent),phone:L.phone(v.phone),class:v.class,academicYear:cat.academicYear,
        note:typeof v.note==='string'?v.note.trim().slice(0,300):''};
    });
    const ref=col(uid,'erp_admissions').doc(id);
    return db.runTransaction(async tx=>{
      const old=await tx.get(ref);
      const signature=L.signatures(input);
      if(old.exists){
        if(old.data().signature!==signature)throw err('already-exists','Admission request was already saved.');
        return {saved:true};
      }
      tx.create(ref,{...input,status:'enquiry',signature,createdAt:new Date()});return {saved:true};
    });
  });
  api.eduSetAdmissionStage=onCall(opts,async req=>{
    const uid=await requireOwner(req),v=req.data??{},id=reqId(v.id);
    if(!['enquiry','follow-up','closed'].includes(v.status))throw err('invalid-argument','Invalid stage.');
    return db.runTransaction(async tx=>{
      const ref=col(uid,'erp_admissions').doc(id),snap=await tx.get(ref);
      if(!snap.exists)throw err('not-found','Admission missing.');
      if(snap.data().status==='enrolled')throw err('failed-precondition','Enrolled admission cannot be changed.');
      tx.update(ref,{status:v.status,updatedAt:new Date()});return {saved:true};
    });
  });
  api.eduEnrollAdmission=onCall(opts,async req=>{
    const uid=await requireOwner(req),v=req.data??{},id=reqId(v.id);
    return db.runTransaction(async tx=>{
      const a=col(uid,'erp_admissions').doc(id);
      const [snap,g,config,existing]=await Promise.all([tx.get(a),tx.get(guard(uid)),tx.get(C.ref(db,uid)),bounded(tx,uid)]);
      if(!snap.exists)throw err('not-found','Admission missing.');
      const d=snap.data();
      if(d.status==='enrolled')return {enrolled:true,studentId:d.studentId};
      if(d.status==='closed')throw err('failed-precondition','Reopen the admission before enrolling.');
      if(existing.length>=5000)throw err('resource-exhausted','Roster limit reached.');
      const cat=C.catalog(config.data());
      const result=failValidation(()=>L.buildImport([{...d,subjectFees:v.subjectFees,discount:v.discount??0}],existing,g.data(),cat,1));
      const ref=col(uid,'students').doc();
      tx.create(ref,{...result.rows[0],studentId:ref.id,userId:uid,admissionId:id,createdAt:new Date()});
      tx.update(a,{status:'enrolled',studentId:ref.id,enrolledAt:new Date()});
      tx.set(guard(uid),{lastRollByClass:result.counters,revision:Number(g.data()?.revision??0)+1,updatedAt:new Date()},{merge:true});
      return {enrolled:true,studentId:ref.id};
    });
  });
  api.eduListExpenses=onCall(opts,async req=>{
    const uid=await requireOwner(req),month=req.data?.month;
    if(typeof month!=='string'||!/^20\d\d-(0[1-9]|1[0-2])$/.test(month))throw err('invalid-argument','Choose a valid month.');
    const s=await col(uid,'erp_finance').where('month','==',month).limit(501).get();
    if(s.size>500)throw err('resource-exhausted','Monthly ledger needs pagination.');
    const rows=s.docs.map(d=>{const a=d.data();return {id:d.id,kind:a.kind,label:a.label,teacherUid:a.teacherUid??null,date:a.date,amount:a.amount};});
    return {rows,total:rows.reduce((n,r)=>n+r.amount,0)};
  });
  api.eduRecordExpense=onCall(opts,async req=>{
    const uid=await requireOwner(req),v=req.data??{},id=reqId(v.requestId);
    const input=failValidation(()=>{
      if(!['salary','expense'].includes(v.kind))throw Error('Select salary or expense.');
      const date=L.day(v.date),amount=L.rupees(v.amount);
      if(!amount)throw Error('Amount must be positive.');
      if(v.kind==='salary'&&!L.safeId(v.teacherUid))throw Error('Choose a teacher.');
      return {kind:v.kind,label:L.name(v.label),date,month:date.slice(0,7),amount,teacherUid:v.kind==='salary'?v.teacherUid:null};
    });
    const key=input.kind==='salary'?'salary_'+input.teacherUid+'_'+input.month:id;
    return db.runTransaction(async tx=>{
      const ref=col(uid,'erp_finance').doc(key);
      const [old,plan]=await Promise.all([tx.get(ref),getPlan(tx,uid)]);
      const signature=L.signatures(input);
      if(old.exists){
        if(old.data().signature!==signature)throw err('already-exists','Salary for this teacher/month or expense request already exists.');
        return {saved:true};
      }
      if(!plan.finance)throw err('permission-denied','Institute finance requires Pro.');
      if(input.teacherUid){
        const t=await tx.get(col(uid,'teachers').doc(input.teacherUid));
        if(!t.exists)throw err('not-found','Teacher not found in this institute.');
      }
      tx.create(ref,{...input,signature,createdAt:new Date()});return {saved:true};
    });
  });
  return api;
};
