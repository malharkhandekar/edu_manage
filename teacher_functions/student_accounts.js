'use strict';
const crypto=require('node:crypto');
const S=require('./student_identity');
const A=require('./account_security');
const D=require('./student_dashboard_logic');
const Day5=require('./erp_day5');
const {Timestamp}=require('firebase-admin/firestore');
const C=require('./institute_catalog');

module.exports=function register({onCall,onDocumentWritten,HttpsError,opts,db,auth,requireOwner,failValidation,maintenanceHooks}){
  const error=(code,msg)=>new HttpsError(code,msg);
  const deny=()=>error('permission-denied','Student account is unavailable. Contact your coaching owner.');
  const generic=()=>error('internal','Student account operation could not finish. Refresh and retry, or ask the owner.');
  const ownerRef=uid=>db.collection('users').doc(uid);
  const studentRef=(uid,sid)=>ownerRef(uid).collection('students').doc(sid);
  const configRef=uid=>db.collection('portal_internal').doc(uid).collection('student_settings').doc('config');
  const accountRef=(uid,sid)=>db.collection('portal_internal').doc(uid).collection('student_accounts').doc(sid);
  const memberRef=uid=>db.collection('portal_access').doc(uid);
  const claimRef=code=>db.collection('portal_institute_codes').doc(code); // default-deny for clients
  const lockRef=(uid,sid)=>db.collection('portal_internal').doc(uid).collection('student_locks').doc(sid);
  const leaseMs=90000;
  const studentId=data=>failValidation(()=>{
    if(!S.validStudentId(data?.studentId))throw new Error('Select an existing student.');
    return data.studentId;
  });
  const result=(d,password=null)=>({loginId:d.loginId,prn:d.prn,password,alreadyCreated:password===null,
    expiresAt:password===null?null:d.tempExpiresAt});
  const enabled=(d)=>d.status==='ready'&&d.active===true;
  async function lock(owner,sid,action){
    const ref=lockRef(owner,sid), lease=crypto.randomUUID();
    await db.runTransaction(async tx=>{
      const snap=await tx.get(ref);
      if(snap.exists&&Number(snap.data().until)>Date.now())throw error('aborted','An account action is in progress. Try again shortly.');
      tx.set(ref,{lease,until:Date.now()+leaseMs});
    });
    try{return await action();}
    finally{
      try{await db.runTransaction(async tx=>{
        const snap=await tx.get(ref);
        if(snap.exists&&snap.data().lease===lease)tx.delete(ref);
      });}catch(_){}
    }
  }
  async function checked(owner,sid,{allowDisabled=false}={}){
    const [account,learner]=await Promise.all([accountRef(owner,sid).get(),studentRef(owner,sid).get()]);
    const d=account.data();
    if(!d||A.archived(learner.data())||d.status!=='ready'||d.studentId!==sid||
       !S.validStudentId(d.uid)||!S.emailFor(d.loginId)||(!allowDisabled&&!enabled(d)))throw deny();
    const [member,identity]=await Promise.all([memberRef(d.uid).get(),auth.getUser(d.uid)]);
    const m=member.data();
    if(!m||m.uid!==d.uid||m.ownerUid!==owner||m.studentId!==sid||m.role!=='student'||
       m.loginId!==d.loginId||identity.email!==S.emailFor(d.loginId))throw deny();
    return {d,m,identity,student:learner.data(),ref:account.ref,member:member.ref};
  }
  function currentToken(request,identity){
    const authTime=Number(request.auth?.token?.auth_time||0)*1000;
    const validAfter=Date.parse(identity.tokensValidAfterTime||'');
    if(!request.auth||identity.uid!==request.auth.uid||identity.disabled||
       request.auth.token.email!==identity.email||
       (Number.isFinite(validAfter)&&authTime<validAfter))throw deny();
    return authTime;
  }
  async function self(request){
    if(!request.auth)throw error('unauthenticated','Sign in again.');
    const m=(await memberRef(request.auth.uid).get()).data();
    if(!m||m.uid!==request.auth.uid||m.role!=='student'||!S.validStudentId(m.ownerUid)||
       !S.validStudentId(m.studentId)||m.active!==true)throw deny();
    const state=await checked(m.ownerUid,m.studentId);
    const authTime=currentToken(request,state.identity);
    if(!A.freshSession(request.auth.token,state.identity,state.m))throw deny();
    if(!S.profileForStudent(request.auth.uid,request.auth.token.email,state.m,state.d,state.student))throw deny();
    if(state.m.mustChangePassword!==false&&(!Number.isFinite(state.m.tempExpiresAt)||state.m.tempExpiresAt<=Date.now()))
      throw error('failed-precondition','Temporary password expired. Ask the owner to reset it.');
    return {...state,owner:m.ownerUid,sid:m.studentId,authTime};
  }
  async function reserve(owner,sid){
    const index=accountRef(owner,sid), config=configRef(owner);
    const uid=db.collection('portal_access').doc().id;
    return db.runTransaction(async tx=>{
      const [account,student,settings,profile,root]=await Promise.all([
        tx.get(index),tx.get(studentRef(owner,sid)),tx.get(config),
        tx.get(ownerRef(owner).collection('profile').doc(owner)),tx.get(ownerRef(owner))]);
      if(A.archived(student.data()))throw error('not-found','Student is archived or not synced.');
      if(account.exists){
        const a=account.data();
        if(a.status==='ready')return {...a,done:true};
        // The caller holds the account's exclusive action lease. Reuse its reservation.
        return a;
      }
      let instituteCode=settings.data()?.code;
      const last=Number(settings.data()?.lastPrn||0);
      if(!Number.isSafeInteger(last)||last<0||last>=S.MAX_PRN)
        throw error('resource-exhausted','Student account pilot limit reached.');
      if(!instituteCode){
        const base=S.instituteBase(profile.data()?.coachingName||root.data()?.coachingName||'EduManage Institute');
        for(let i=1;i<=40;i++){
          const code=base+(i===1?'':i.toString());
          const claim=await tx.get(claimRef(code));
          if(!claim.exists||claim.data().ownerUid===owner){
            instituteCode=code;
            if(!claim.exists)tx.create(claimRef(code),{ownerUid:owner});
            break;
          }
        }
        if(!instituteCode)throw error('resource-exhausted','Institute code needs administrator review.');
      }else{
        const claim=await tx.get(claimRef(instituteCode));
        if(!claim.exists||claim.data().ownerUid!==owner)throw deny();
      }
      const identity=S.studentAlias(student.data().name,last+1,instituteCode);
      const a={uid,studentId:sid,loginId:identity.loginId,prn:identity.prn,email:identity.email,
        status:'reserved',active:false};
      tx.set(config,{code:instituteCode,lastPrn:last+1});
      tx.create(index,a);
      return a;
    });
  }

  const eduListStudentAccounts=onCall(opts,async request=>{
    const owner=await requireOwner(request), cls=request.data?.className;
    if(!(await C.load(db,owner)).classes.includes(cls))throw error('invalid-argument','Choose a valid class.');
    const [students,settings]=await Promise.all([
      ownerRef(owner).collection('students').where('class','==',cls).limit(201).get(),configRef(owner).get()]);
    if(students.size>200)throw error('resource-exhausted','Class exceeds the 200-student pilot limit.');
    const accounts=students.empty?[]:await db.getAll(...students.docs.map(d=>accountRef(owner,d.id)));
    return {instituteCode:settings.data()?.code??null,rows:students.docs.map((s,i)=>{
      const d=s.data(),a=accounts[i].data();
      return {studentId:s.id,name:String(d.name??''),roll:String(d.roll??''),className:cls,
        status:A.archived(d)?'archivedRecord':a?(a.status==='ready'?(a.active?'active':a.archived?'archived':'disabled'):'pending'):'unlinked',
        loginId:a?.loginId??null,prn:a?.prn??null,mustChangePassword:a?.mustChangePassword??null,
        studentPermissions:D.permissions(a?.studentPermissions)};
    })};
  });
  const eduCreateStudentAccount=onCall(opts,async request=>{
    const owner=await requireOwner(request),sid=studentId(request.data);
    return lock(owner,sid,async()=>{
      const a=await reserve(owner,sid);
      if(a.done)return result(a);
      const password=S.temporaryPassword(a.prn),tempExpiresAt=Date.now()+S.TEMP_MS;
      const index=accountRef(owner,sid),member=memberRef(a.uid);
      try{
        let identity;
        try{identity=await auth.getUser(a.uid);}catch(e){if(e.code!=='auth/user-not-found')throw e;}
        const learner=await studentRef(owner,sid).get();
        if(A.archived(learner.data()))throw deny();
        if(identity){
          if(identity.email!==a.email)throw deny();
          await auth.updateUser(a.uid,{disabled:true,password});
          await auth.revokeRefreshTokens(a.uid);
        }else{
          await auth.createUser({uid:a.uid,email:a.email,password,
            displayName:String(learner.data().name||'Student').slice(0,100),disabled:true});
        }
        const link={uid:a.uid,ownerUid:owner,studentId:sid,role:'student',
          loginId:a.loginId,prn:a.prn,active:false,mustChangePassword:true,tempExpiresAt,
          studentPermissions:D.permissions(null)};
        await member.set(link);
        await auth.updateUser(a.uid,{disabled:false});
        await db.runTransaction(async tx=>{
          const current=await tx.get(studentRef(owner,sid));
          if(A.archived(current.data()))throw deny();
          tx.update(member,{active:true});
          tx.update(index,{status:'ready',active:true,archived:false,credentialChanging:false,mustChangePassword:true,tempExpiresAt,studentPermissions:D.permissions(null)});
        });
        return result({...a,tempExpiresAt},password);
      }catch(e){
        // Membership stays fail-closed until the reservation is finalized.
        throw e instanceof HttpsError?e:generic();
      }
    });
  });

  const eduResetStudentPassword=onCall(opts,async request=>{
    const owner=await requireOwner(request),sid=studentId(request.data);
    return lock(owner,sid,async()=>{
      const t=await checked(owner,sid,{allowDisabled:true});
      const password=S.temporaryPassword(t.d.prn),tempExpiresAt=Date.now()+S.TEMP_MS;
      // Close academic access during reset before touching Auth.
      const batch=db.batch();
      batch.update(t.ref,{mustChangePassword:true,tempExpiresAt,credentialChanging:true});
      batch.update(t.member,{mustChangePassword:true,tempExpiresAt,credentialChanging:true});
      await batch.commit();
      try{
        await auth.updateUser(t.d.uid,{password});
        await auth.revokeRefreshTokens(t.d.uid);
        const end=db.batch(), update={credentialChanging:false,sessionNotBefore:A.newSessionBoundary()};
        end.update(t.ref,update);end.update(t.member,update);await end.commit();
        return result({...t.d,tempExpiresAt},password);
      }catch(_){throw generic();}
    });
  });

  const eduSetStudentActive=onCall(opts,async request=>{
    const owner=await requireOwner(request),sid=studentId(request.data),active=request.data?.active;
    if(typeof active!=='boolean')throw error('invalid-argument','Choose active or disabled.');
    return lock(owner,sid,async()=>{
      const t=await checked(owner,sid,{allowDisabled:true});
      const update=async()=>{
        const batch=db.batch();
        batch.update(t.ref,{active,...(active?{archived:false,sessionNotBefore:A.newSessionBoundary()}: {})});batch.update(t.member,{active,...(active?{archived:false,sessionNotBefore:A.newSessionBoundary()}: {})});await batch.commit();
      };
      try{
        if(!active){await update();await auth.updateUser(t.d.uid,{disabled:true});await auth.revokeRefreshTokens(t.d.uid);}
        else{
          if(t.d.archived===true){
            const reset=db.batch(), state={mustChangePassword:true,tempExpiresAt:0};
            reset.update(t.ref,state);reset.update(t.member,state);await reset.commit();
          }
          await auth.updateUser(t.d.uid,{disabled:false});await update();
        }
        return {active};
      }catch(_){throw generic();}
    });
  });

  const eduStudentBranding=onCall(opts,async request=>{
    const t=await self(request);
    if(t.m.mustChangePassword!==false)throw error('failed-precondition','Change the temporary password first.');
    return C.branding(db,t.owner);
  });
  const eduStudentIdentity=onCall(opts,async request=>{
    const t=await self(request);
    return {loginId:t.m.loginId,prn:t.m.prn,name:String(t.student.name??''),
      className:String(t.student.class??''),roll:String(t.student.roll??''),
      mustChangePassword:t.m.mustChangePassword!==false};
  });

  const eduStudentChangePassword=onCall(opts,async request=>{
    const password=failValidation(()=>S.validateNewPassword(request.data?.newPassword));
    const initial=await self(request);
    return lock(initial.owner,initial.sid,async()=>{
      const t=await self(request);
      if(!A.recent(request.auth.token))throw error('unauthenticated','Sign out and sign in again before changing your password.');
      try{
        const begin=db.batch(), block={mustChangePassword:true,credentialChanging:true};
        begin.update(t.ref,block);begin.update(t.member,block);await begin.commit();
        await auth.updateUser(t.d.uid,{password});
        await auth.revokeRefreshTokens(t.d.uid);
        const batch=db.batch(), end={mustChangePassword:false,tempExpiresAt:null,credentialChanging:false,sessionNotBefore:A.newSessionBoundary()};
        batch.update(t.ref,end);
        batch.update(t.member,end);
        await batch.commit();
        return {changed:true};
      }catch(_){throw generic();}
    });
  });
  const eduSetStudentPermissions=onCall(opts,async request=>{
    const owner=await requireOwner(request),sid=studentId(request.data);
    const studentPermissions=failValidation(()=>D.validatePermissions(request.data?.permissions));
    return lock(owner,sid,async()=>{
      const t=await checked(owner,sid,{allowDisabled:true});
      const batch=db.batch();
      batch.update(t.ref,{studentPermissions});
      batch.update(t.member,{studentPermissions});
      await batch.commit();
      return {saved:true};
    });
  });

  const academicRecords=async(tx,owner,sid,module,period)=>{
    // Single-field query scoped to the authenticated student's immutable ID.
    // No caller-supplied student or owner path is accepted by the read endpoint.
    const cap=D.LIMITS[module];
    let query=ownerRef(owner).collection(module).where('studentId','==',sid);
    if(module==='attendance'){
      const range=D.monthBounds(period);
      query=query.where('dateStr','>=',range.start).where('dateStr','<=',range.end);
    }
    const snap=await tx.get(query.limit(cap+1));
    if(snap.size>cap)return null;
    return snap.docs.map(d=>d.data());
  };
  const eduStudentDashboard=onCall(opts,async request=>{
    if(!request.data||Object.keys(request.data).some(k=>k!=='month'))
      throw error('invalid-argument','Only the attendance month can be selected.');
    const period=failValidation(()=>D.studentMonth(request.data.month));
    const initial=await self(request);
    if(initial.m.mustChangePassword!==false)
      throw error('failed-precondition','Set your own password before accessing academic records.');
    // Recheck current membership, linked student, permissions and account index
    // within the same transaction that reads the records.
    return db.runTransaction(async tx=>{
      const [mSnap,aSnap,sSnap]=await Promise.all([
        tx.get(memberRef(request.auth.uid)),tx.get(accountRef(initial.owner,initial.sid)),
        tx.get(studentRef(initial.owner,initial.sid))]);
      const m=mSnap.data(),a=aSnap.data(),student=sSnap.data();
      if(!S.profileForStudent(request.auth.uid,request.auth.token.email,m,a,student)||
         m.ownerUid!==initial.owner||m.studentId!==initial.sid||m.mustChangePassword!==false||
         a.mustChangePassword!==false||!A.freshSession(request.auth.token,initial.identity,m)||a.credentialChanging===true)throw deny();
      const p=D.permissions(m.studentPermissions), indexP=D.permissions(a.studentPermissions);
      for(const k of D.FLAGS)p[k]=p[k]&&indexP[k];
      const response={name:String(student.name??''),loginId:m.loginId,prn:m.prn,
        className:String(student.class??''),roll:String(student.roll??''),
        subjects:Array.isArray(student.subjects)?student.subjects.filter(s=>typeof s==='string').slice(0,50):[],
        permissions:p,limits:[],updatedAt:Date.now()};
      if(p.viewAttendance){
        const rows=await academicRecords(tx,initial.owner,initial.sid,'attendance',period);
        if(rows===null)response.limits.push('attendance');
        else response.attendance=D.attendance(rows,initial.owner,initial.sid,period);
      }
      if(p.viewMarks){
        const rows=await academicRecords(tx,initial.owner,initial.sid,'marks');
        if(rows===null)response.limits.push('marks');
        else response.marks=D.marks(rows,initial.owner,initial.sid);
      }
      if(p.viewFees){
        const rows=await academicRecords(tx,initial.owner,initial.sid,'fees');
        if(rows===null)response.limits.push('fees');
        else response.fees=D.fees(student,rows,initial.owner,initial.sid);
      }
      if(p.viewTimetable){
        const timetable=await Day5.studentTimetable(db,tx,initial.owner,student);
        if(timetable===null)response.limits.push('timetable');
        else response.timetable=timetable;
      }
      if(p.viewNotices){
        const snap=await tx.get(accountRef(initial.owner,initial.sid).collection('notices')
          .orderBy('createdAt','desc').limit(D.LIMITS.notices));
        const privateNotices=snap.docs.map(d=>d.data()).filter(d=>p.viewFees||d.kind!=='feeReminder').map(D.noticeProjection);
        const announcements=await Day5.studentAnnouncements(db,tx,initial.owner,initial.sid,student);
        response.notices=[...privateNotices,...announcements].sort((a,b)=>(b.createdAt??0)-(a.createdAt??0)).slice(0,D.LIMITS.notices);
      }
      return response;
    });
  });

  const eduSendStudentNotice=onCall(opts,async request=>{
    const owner=await requireOwner(request),sid=studentId(request.data);
    const payload=failValidation(()=>D.validateNotice(request.data));
    // Owner-only, single-recipient in-app inbox; no external message is sent.
    return db.runTransaction(async tx=>{
      const index=accountRef(owner,sid),notice=index.collection('notices').doc(payload.requestId);
      const [aSnap,sSnap,existing]=await Promise.all([tx.get(index),tx.get(studentRef(owner,sid)),tx.get(notice)]);
      const a=aSnap.data(),student=sSnap.data();
      if(!a||A.archived(student)||!enabled(a)||a.studentId!==sid||!S.validStudentId(a.uid)||!S.emailFor(a.loginId))throw deny();
      const m=(await tx.get(memberRef(a.uid))).data();
      if(!S.profileForStudent(a.uid,S.emailFor(a.loginId),m,a,student)||
         m.ownerUid!==owner||m.studentId!==sid||!D.permissions(m.studentPermissions).viewNotices||
         !D.permissions(a.studentPermissions).viewNotices)
        throw error('failed-precondition','Enable notices for this active student first.');
      if(existing.exists){
        const prior=existing.data();
        if(prior.kind!==payload.kind||prior.inputMessage!==payload.message)
          throw error('already-exists','This message was already sent with different details.');
        return {sent:true,duplicate:true};
      }
      let title='Message from your institute',message=payload.message;
      if(payload.kind==='feeReminder'){
        if(!D.permissions(m.studentPermissions).viewFees||!D.permissions(a.studentPermissions).viewFees)
          throw error('failed-precondition','Enable the student fee permission before sending a fee reminder.');
        const records=await academicRecords(tx,owner,sid,'fees');
        if(records===null)throw error('resource-exhausted','Fee history needs owner review before sending a reminder.');
        const bill=D.fees(student,records,owner,sid);
        if(!bill.configured||bill.pending<=0)throw error('failed-precondition','No outstanding course fees to remind.');
        title='Course fee reminder';
        message='Your synced course fee balance is ₹'+bill.pending+
          '. Please contact your coaching owner to confirm payment arrangements. This balance may change after later payments.';
      }
      tx.create(notice,{kind:payload.kind,title,message,inputMessage:payload.message,createdAt:Timestamp.now()});
      return {sent:true};
    });
  });
  // Keep academic/financial history. Disable the linked Auth identity and
  // membership, rather than deleting the account or reusing its PRN.
  async function archiveAccount(owner,sid,onlyIfRemoved){
    return lock(owner,sid,async()=>{
      const index=accountRef(owner,sid);
      const [aSnap,snap]=await Promise.all([index.get(),studentRef(owner,sid).get()]);
      if(onlyIfRemoved&&!A.archived(snap.data()))return {archived:false};
      const a=aSnap.data();
      if(!a)return {archived:false}; // no linked account
      if(a.studentId!==sid||!S.validStudentId(a.uid)||S.emailFor(a.loginId)!==a.email)throw deny();
      const member=memberRef(a.uid), m=(await member.get()).data();
      if(m&&(m.uid!==a.uid||m.role!=='student'||m.ownerUid!==owner||m.studentId!==sid||m.loginId!==a.loginId))throw deny();
      const blocked={active:false,archived:true,archiveComplete:false,archivedAt:Date.now()};
      const batch=db.batch();batch.update(index,blocked);
      if(m)batch.update(member,blocked);
      await batch.commit();
      // Auth identity may be absent for a partially provisioned reservation.
      let identity;
      try{identity=await auth.getUser(a.uid);}catch(e){if(e.code!=='auth/user-not-found')throw e;}
      if(identity){
        if(identity.email!==a.email)throw deny();
        await auth.updateUser(a.uid,{disabled:true});
        await auth.revokeRefreshTokens(a.uid);
      }
      await index.update({archiveComplete:true});
      return {archived:true};
    });
  }
  if(maintenanceHooks)maintenanceHooks.archiveAccount=archiveAccount;
  const eduArchiveStudentLogin=onCall(opts,async request=>{
    const owner=await requireOwner(request),sid=studentId(request.data);
    return archiveAccount(owner,sid,false);
  });
  // Also repair historic orphans that predate this trigger. The owner can
  // rerun this bounded check; never create or reactivate anyone here.
  const eduRepairStudentLogins=onCall(opts,async request=>{
    const owner=await requireOwner(request);
    const accounts=await db.collection('portal_internal').doc(owner).collection('student_accounts').limit(S.MAX_PRN+1).get();
    if(accounts.size>S.MAX_PRN)throw error('resource-exhausted','Account index needs administrator review.');
    let repaired=0,remaining=0,failed=0;
    for(let i=0;i<accounts.docs.length;i+=100){
      const group=accounts.docs.slice(i,i+100);
      const learners=await db.getAll(...group.map(d=>studentRef(owner,d.id)));
      for(let j=0;j<group.length;j++){
        if(!A.archived(learners[j].data()))continue;
        const d=group[j].data();
        if(d.archived===true&&d.active===false&&d.archiveComplete===true)continue;
        if(repaired+failed>=20){remaining++;continue;}
        try{if((await archiveAccount(owner,group[j].id,true)).archived)repaired++;}
        catch(_){failed++;}
      }
    }
    return {repaired,remaining,failed};
  });
  const eduReconcileStudentAccount=onDocumentWritten({
    document:'users/{ownerUid}/students/{studentId}',region:opts.region,
    timeoutSeconds:60,maxInstances:2,retry:true
  },async event=>{
    if(!A.archived(event.data?.after?.data()))return;
    // Events may be duplicated/out of order. Re-read the current record and
    // serialize against provisioning/reset/activation.
    await archiveAccount(event.params.ownerUid,event.params.studentId,true);
  });
  return {eduStudentBranding,eduListStudentAccounts,eduCreateStudentAccount,eduResetStudentPassword,
    eduSetStudentActive,eduStudentIdentity,eduStudentChangePassword,eduSetStudentPermissions,
    eduStudentDashboard,eduSendStudentNotice,eduArchiveStudentLogin,eduRepairStudentLogins,eduReconcileStudentAccount};
};
