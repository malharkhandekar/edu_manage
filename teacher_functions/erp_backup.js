'use strict';
const {FieldValue}=require('firebase-admin/firestore');
const B=require('./backup_logic'), A=require('./account_security');
module.exports=function register({onCall,HttpsError,opts,db,requireOwner}){
  const long={...opts,timeoutSeconds:540};
  const err=(code,message)=>new HttpsError(code,message);
  const root=uid=>db.collection('users').doc(uid);
  const versions=uid=>root(uid).collection('erp_backups');
  const meta=uid=>root(uid).collection('erp_backup_meta').doc('state');
  const leaseMs=660000;
  const id=(v,label)=>{if(typeof v!=='string'||!v.length||v.length>512||v.includes('/')||v==='.'||v==='..')throw err('invalid-argument','Invalid '+label+'.');return v;};
  const backupId=v=>{if(typeof v!=='string'||!/^[A-Za-z0-9]{20}$/.test(v))throw err('invalid-argument','Invalid backup ID.');return v;};
  const snapshotRows=s=>s.docs.map(d=>({id:d.id,data:d.data()}));
  const publicMeta=s=>{const d=s.data();return {id:s.id,status:d.status,createdAt:d.createdAt,counts:d.counts??{},total:d.total??0};};
  const checked=async(tx,uid,bid)=>{
    const ref=versions(uid).doc(bid),s=await tx.get(ref);
    if(!s.exists||s.data().status!=='ready')throw err('not-found','Completed backup not found.');
    return ref;
  };
  async function release(uid,token){
    await db.runTransaction(async tx=>{const s=await tx.get(meta(uid));if(s.data()?.lock===token)tx.set(meta(uid),{lock:null,lockUntil:0},{merge:true});});
  }
  const eduListBackups=onCall(opts,async req=>{
    const uid=await requireOwner(req);
    const [s,m,legacy]=await Promise.all([versions(uid).orderBy('createdAt','desc').limit(B.MAX_VERSIONS).get(),meta(uid).get(),root(uid).collection('backup_meta').doc('latest').get()]);
    return {rows:s.docs.map(publicMeta),latestId:m.data()?.latestId??null,legacy:legacy.exists,maxVersions:B.MAX_VERSIONS,maxRecords:B.MAX_RECORDS};
  });
  const eduCreateBackup=onCall(long,async req=>{
    const uid=await requireOwner(req), ref=versions(uid).doc(), token=ref.id;
    await db.runTransaction(async tx=>{
      const [m,all]=await Promise.all([tx.get(meta(uid)),tx.get(versions(uid).limit(B.MAX_VERSIONS))]);
      if(Number(m.data()?.lockUntil??0)>Date.now())throw err('aborted','A backup operation is already running.');
      if(all.size>=B.MAX_VERSIONS)throw err('resource-exhausted','Keep up to five versions. Remove an older or incomplete backup first.');
      tx.set(meta(uid),{lock:token,lockUntil:Date.now()+leaseMs},{merge:true});
      tx.create(ref,{status:'writing',createdAt:Date.now()});
    });
    try{
      // All four collections are read at one Firestore transaction read time.
      const groups=await db.runTransaction(tx=>Promise.all(B.MODULES.map(m=>tx.get(root(uid).collection(m).limit(B.MAX_RECORDS+1)))),{readOnly:true});
      const counts=Object.fromEntries(groups.map((s,i)=>[B.MODULES[i],s.size]));
      const total=groups.reduce((n,s)=>n+s.size,0);
      if(total>B.MAX_RECORDS)throw err('resource-exhausted','Backup exceeds the 5,000-record pilot limit. Existing backups are unchanged.');
      // Document-per-record with smaller batches; no 1 MiB aggregate map.
      // One document per write avoids aggregate request-size limits for unusually large records.
      const rows=groups.flatMap((g,i)=>g.docs.map(d=>[ref.collection(B.MODULES[i]).doc(d.id),d.data()]));
      for(let i=0;i<rows.length;i+=8)await Promise.allSettled(rows.slice(i,i+8).map(([r,d])=>r.create(d))).then(results=>{
        if(results.some(r=>r.status==='rejected'))throw Error('Snapshot write failed.');
      });
      await db.runTransaction(async tx=>{
        const m=await tx.get(meta(uid));
        if(m.data()?.lock!==token)throw err('aborted','Backup operation expired.');
        tx.update(ref,{status:'ready',total,counts,completedAt:Date.now()});
        tx.set(meta(uid),{latestId:ref.id,lock:null,lockUntil:0},{merge:true});
      });
      return {id:ref.id,total,counts};
    }catch(e){
      // A partially-written version can never be recovered. Keep older versions.
      try{await db.runTransaction(async tx=>{const s=await tx.get(ref);if(s.data()?.status==='writing')tx.update(ref,{status:'failed'});});}catch(_){}
      throw e instanceof HttpsError?e:err('internal','Backup could not finish. Refresh backups; the previous completed version is unchanged.');
    }finally{try{await release(uid,token);}catch(_){}}
  });
  const eduDeleteBackup=onCall(long,async req=>{
    const uid=await requireOwner(req),bid=backupId(req.data?.backupId),token=versions(uid).doc().id;
    const ref=versions(uid).doc(bid);
    await db.runTransaction(async tx=>{
      const [s,m]=await Promise.all([tx.get(ref),tx.get(meta(uid))]);
      if(!s.exists)throw err('not-found','Backup not found.');
      if(m.data()?.latestId===bid)throw err('failed-precondition','Keep the latest completed backup.');
      if(Number(m.data()?.lockUntil??0)>Date.now())throw err('aborted','A backup operation is already running.');
      tx.set(meta(uid),{lock:token,lockUntil:Date.now()+leaseMs},{merge:true});
      tx.update(ref,{status:'deleting'});
    });
    try{
      // Delete only inside this owner's selected backup. Never touch live data.
      for(const m of B.MODULES){
        while(true){
          const page=await ref.collection(m).limit(100).get();
          if(page.empty)break;
          const batch=db.batch();
          for(const d of page.docs)batch.delete(d.ref);
          await batch.commit();
        }
      }
      await ref.delete();return {deleted:true};
    }catch(_){throw err('internal','Could not remove the backup. Retry removal after refreshing.');}
    finally{try{await release(uid,token);}catch(_){}}
  });
  const eduListRecoveryStudents=onCall(opts,async req=>{
    const uid=await requireOwner(req),bid=backupId(req.data?.backupId),cls=req.data?.className;
    if(typeof cls!=='string'||!cls.trim()||cls.length>80)throw err('invalid-argument','Choose a class.');
    return db.runTransaction(async tx=>{
      const ref=await checked(tx,uid,bid);
      const [old,current]=await Promise.all([tx.get(ref.collection('students').where('class','==',cls).limit(1001)),tx.get(root(uid).collection('students').limit(B.MAX_RECORDS+1))]);
      if(old.size>1000||current.size>B.MAX_RECORDS)throw err('resource-exhausted','Recovery roster exceeds the pilot limit.');
      const ids=new Set(current.docs.map(d=>d.id));
      return {rows:old.docs.filter(d=>!ids.has(d.id)&&!A.archived(d.data())).map(d=>({id:d.id,name:String(d.data().name??''),roll:String(d.data().roll??'')}))};
    },{readOnly:true});
  });
  const eduRecoverStudent=onCall(opts,async req=>{
    const uid=await requireOwner(req),bid=backupId(req.data?.backupId),sid=id(req.data?.studentId,'student ID');
    const liveRef=root(uid), studentRef=liveRef.collection('students').doc(sid),guard=liveRef.collection('roll_counters').doc('allocation');
    return db.runTransaction(async tx=>{
      const ref=await checked(tx,uid,bid);
      const account=db.collection('portal_internal').doc(uid).collection('student_accounts').doc(sid);
      const [saved,current,g,linked]=await Promise.all([tx.get(ref.collection('students').doc(sid)),tx.get(studentRef),tx.get(guard),tx.get(account)]);
      const a=linked.data();
      if(a&&(a.archived!==true||a.active!==false||a.archiveComplete!==true))
        throw err('failed-precondition','Linked login has not been fully disabled. Run Repair student logins before recovery.');
      if(!saved.exists)throw err('not-found','Student is not in this backup.');
      if(current.exists)throw err('already-exists','Student already exists. No data was overwritten.');
      const cls=saved.data().class;
      if(typeof cls!=='string'||!cls)throw err('failed-precondition','Invalid class in backup.');
      const classmates=await tx.get(liveRef.collection('students').where('class','==',cls).limit(1001));
      if(classmates.size>1000)throw err('resource-exhausted','Class exceeds the safe recovery limit.');
      const modules=B.MODULES.slice(1),history=async base=>Object.fromEntries(await Promise.all(modules.map(async m=>{
        const r=await tx.get(base.collection(m).where('studentId','==',sid).limit(B.MAX_RECOVERY_WRITES+1));
        if(r.size>B.MAX_RECOVERY_WRITES)throw err('resource-exhausted','Student history exceeds the safe atomic recovery limit.');
        return [m,snapshotRows(r)];
      })));
      const [savedHistory,liveHistory]=await Promise.all([history(ref),history(liveRef)]);
      let plan;
      try{plan=B.recoveryPlan({uid,sid,student:saved.data(),exists:false,classmates:classmates.docs.map(d=>d.data()),saved:savedHistory,live:liveHistory,guard:g.data()});}
      catch(e){throw err('failed-precondition',e.message);}
      tx.create(studentRef,plan.student);
      for(const row of plan.records)tx.create(liveRef.collection(row.module).doc(row.id),row.data);
      tx.set(guard,{...plan.guard,updatedAt:FieldValue.serverTimestamp()},{merge:true});
      return {restored:1+plan.records.length,skipped:plan.skipped};
    });
  });
  return {eduListBackups,eduCreateBackup,eduDeleteBackup,eduListRecoveryStudents,eduRecoverStudent};
};
