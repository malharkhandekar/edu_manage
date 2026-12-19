'use strict';
const A=require('./account_security');
const C=require('./institute_catalog');
const {FieldValue}=require('firebase-admin/firestore');
const {validateCreate,makeCredentials,newPassword,isManaged,validateTeacherUid,MAX_ACCOUNTS,DOMAIN}=require('./validation');
module.exports=function register({onCall,onDocumentWritten,onSchedule,HttpsError,db,auth,maintenanceHooks}){
const api={};
const opts={region:'asia-south1',maxInstances:2,timeoutSeconds:60};
const OWNER=(uid)=>db.collection('users').doc(uid);
const MEMBERSHIP=(uid)=>db.collection('portal_access').doc(uid);
const INTERNAL=(uid)=>db.collection('portal_internal').doc(uid);
const TEACHER=(ownerUid,teacherUid)=>OWNER(ownerUid).collection('teachers').doc(teacherUid);
const LEASE_MS=90000;
const permissions={viewStudents:false,manageAttendance:false,manageMarks:false,
  manageTimetable:false,sendNotifications:false,viewFees:false,collectFees:false,viewRevenue:false};

async function requireOwner(request) {
  if(!request.auth) throw new HttpsError('unauthenticated','Sign in as the owner.');
  const uid=request.auth.uid, email=request.auth.token.email;
  if(typeof email!=='string'||isManaged(email)) throw new HttpsError('permission-denied','Owner account required.');
  const [profile,membership,identity] = await Promise.all([OWNER(uid).get(),MEMBERSHIP(uid).get(),auth.getUser(uid)]);
  if(!A.freshSession(request.auth.token,identity) || isManaged(identity.email) || membership.exists ||
      !profile.exists || profile.data().uid!==uid ||
      !['admin','owner'].includes(profile.data().role)) {
    throw new HttpsError('permission-denied','Owner profile must be active and registered.');
  }
  return uid;
}
const failValidation=(callback)=>{
  try{return callback();}catch(error){throw new HttpsError('invalid-argument',error.message);}
};
const publicResult=(op,password=null)=>({uid:op.teacherUid,loginId:op.loginId,password,alreadyCreated:password===null});
const safeFailure=(error)=>{
  if(error instanceof HttpsError)return error;
  // Never log or return credentials, raw request bodies or underlying Auth errors.
  return new HttpsError('internal','Account operation could not finish. Refresh the list and retry with the same form.');
};

api.eduCreateTeacher=onCall(opts,async request=>{
  const uid=await requireOwner(request);
  const catalog=await C.load(db,uid);
  const input=failValidation(()=>validateCreate(request.data,catalog));
  const internal=INTERNAL(uid), opRef=internal.collection('create_requests').doc(input.requestId);
  const reservedUid=db.collection('portal_access').doc().id;
  const creds=makeCredentials();
  const now=Date.now();
  // Reserve an idempotent operation and limit account-creation abuse per owner.
  const op=await db.runTransaction(async tx=>{
    const [existing,limits]=await Promise.all([tx.get(opRef),tx.get(internal)]);
    if(existing.exists){
      const data=existing.data();
      if(JSON.stringify(data.input)!==JSON.stringify(input)) {
        // Firestore map iteration order is not guaranteed; compare by value.
        if(data.input?.name!==input.name || data.input?.requestId!==input.requestId ||
            JSON.stringify(data.input?.classes)!==JSON.stringify(input.classes) ||
            JSON.stringify(data.input?.subjects)!==JSON.stringify(input.subjects))
          throw new HttpsError('already-exists','Previous save has different details. Open a new form.');
      }
      if(data.status==='done')return {...data,done:true};
      if(data.status==='working' && Number(data.startedAt)+LEASE_MS>now)
        throw new HttpsError('aborted','Previous save is still processing. Wait and retry.');
      tx.update(opRef,{status:'working',startedAt:now});
      return {...data,status:'working',startedAt:now};
    }
    const count=Number(limits.data()?.createdCount||0);
    if(count>=MAX_ACCOUNTS)throw new HttpsError('resource-exhausted','Pilot account creation limit reached. Contact support.');
    const record={input,teacherUid:reservedUid,loginId:creds.loginId,email:creds.email,
      ownerUid:uid,status:'working',startedAt:now};
    tx.create(opRef,record);
    tx.set(internal,{createdCount:count+1},{merge:true});
    return record;
  });
  if(op.done)return publicResult(op);
  const password=newPassword();
  try{
    // Create disabled until the account and membership are both linked. If a
    // previous invocation failed mid-flight, repair the SAME Auth UID.
    let identity;
    try{identity=await auth.getUser(op.teacherUid);}
    catch(error){if(error.code!=='auth/user-not-found')throw error;}
    if(identity){
      if(identity.email!==op.email)throw new HttpsError('failed-precondition','Account identity mismatch. Contact support.');
      await auth.updateUser(op.teacherUid,{disabled:true,password,displayName:input.name});
      await auth.revokeRefreshTokens(op.teacherUid);
    } else{
      await auth.createUser({uid:op.teacherUid,email:op.email,password,
        displayName:input.name,disabled:true});
    }
    const teacherRef=TEACHER(uid,op.teacherUid), membershipRef=MEMBERSHIP(op.teacherUid);
    const link={uid:op.teacherUid,ownerUid:uid,role:'teacher',loginId:op.loginId,
      name:input.name,classes:input.classes,subjects:input.subjects,
      permissions,active:false,mustChangePassword:true,tempExpiresAt:Date.now()+24*60*60*1000,provisioningRequestId:input.requestId};
    const batch=db.batch();
    batch.set(membershipRef,link);
    batch.set(teacherRef,{...link,createdAt:FieldValue.serverTimestamp()});
    await batch.commit();
    await auth.updateUser(op.teacherUid,{disabled:false});
    // Enable data access only after the Auth account is valid. Completion is
    // atomic across the membership, owner listing and operation marker.
    const finalize=db.batch();
    finalize.update(membershipRef,{active:true});
    finalize.update(teacherRef,{active:true});
    finalize.update(opRef,{status:'done',doneAt:FieldValue.serverTimestamp()});
    await finalize.commit();
    return publicResult(op,password);
  }catch(error){
    // The lease prevents concurrent create requests from both changing Auth.
    // If completion actually succeeded, do not mark it failed.
    try{await db.runTransaction(async tx=>{
      const state=await tx.get(opRef);
      if(state.exists && state.data().status!=='done' && state.data().startedAt===op.startedAt)
        tx.update(opRef,{status:'failed'});
    });}catch(_){}
    throw safeFailure(error);
  }
});

async function checkedTeacher(request) {
  const ownerUid=await requireOwner(request);
  const uid=failValidation(()=>validateTeacherUid(request.data?.uid));
  const membershipRef=MEMBERSHIP(uid), teacherRef=TEACHER(ownerUid,uid);
  const [membership,teacher,identity]=await Promise.all([
    membershipRef.get(),teacherRef.get(),auth.getUser(uid)
  ]);
  const data=membership.data();
  if(!data || !teacher.exists || data.ownerUid!==ownerUid || data.uid!==uid ||
      data.role!=='teacher' || typeof data.loginId!=='string' ||
      identity.email!==data.loginId.toLowerCase()+'@'+DOMAIN) {
    throw new HttpsError('permission-denied','Teacher account not linked to this owner.');
  }
  const opId=data.provisioningRequestId;
  if(typeof opId!=='string'||!/^[a-zA-Z0-9]{20}$/.test(opId)) {
    throw new HttpsError('failed-precondition','Teacher creation needs review.');
  }
  const op=await INTERNAL(ownerUid).collection('create_requests').doc(opId).get();
  if(!op.exists||op.data().status!=='done'||op.data().teacherUid!==uid)
    throw new HttpsError('aborted','Teacher creation is still processing. Wait and retry.');
  return {ownerUid,uid,membershipRef,teacherRef,data};
}

// Separate per-teacher lease prevents simultaneous disable/reset/enable actions.
async function withTeacherLock(request,action) {
  return withTeacherMutationLock(await checkedTeacher(request),action);
}
async function withTeacherMutationLock(teacher,action) {
  const lock=INTERNAL(teacher.ownerUid).collection('teacher_locks').doc(teacher.uid);
  const leaseId=db.collection('portal_internal').doc().id;
  await db.runTransaction(async tx=>{
    const existing=await tx.get(lock);
    if(existing.exists && Number(existing.data().until)>Date.now())
      throw new HttpsError('aborted','Another account action is in progress.');
    tx.set(lock,{leaseId,until:Date.now()+LEASE_MS});
  });
  try{
    // Refresh after obtaining the lock.
    const fresh=await teacher.membershipRef.get();
    if(!fresh.exists||fresh.data().ownerUid!==teacher.ownerUid)
      throw new HttpsError('permission-denied','Teacher link changed.');
    return await action({...teacher,data:fresh.data()});
  }finally{
    try{await db.runTransaction(async tx=>{
      const document=await tx.get(lock);
      if(document.exists && document.data().leaseId===leaseId)tx.delete(lock);
    });}catch(_){}
  }
}

api.eduSetTeacherActive=onCall(opts,async request=>{
  if(typeof request.data?.active!=='boolean')throw new HttpsError('invalid-argument','Choose active or disabled.');
  const active=request.data.active;
  return withTeacherLock(request,async t=>{
    try{
      if(!active){
        const batch=db.batch();
        batch.update(t.membershipRef,{active:false});
        batch.update(t.teacherRef,{active:false});
        await batch.commit();
        await auth.updateUser(t.uid,{disabled:true});
        await auth.revokeRefreshTokens(t.uid);
      }else{
        await auth.updateUser(t.uid,{disabled:false});
        const batch=db.batch();
        const state={active:true,sessionNotBefore:A.newSessionBoundary()};
        batch.update(t.membershipRef,state);
        batch.update(t.teacherRef,state);
        await batch.commit();
      }
      return {active};
    }catch(error){throw safeFailure(error);}
  });
});

api.eduResetTeacherPassword=onCall(opts,async request=>withTeacherLock(request,async t=>{
  try{
    const password=newPassword();
    const tempExpiresAt=Date.now()+24*60*60*1000;
    const begin=db.batch();
    const transition={mustChangePassword:true,credentialChanging:true,tempExpiresAt};
    begin.update(t.membershipRef,transition);
    begin.update(t.teacherRef,transition);
    await begin.commit();
    await auth.updateUser(t.uid,{password});
    await auth.revokeRefreshTokens(t.uid);
    const batch=db.batch(), end={credentialChanging:false,sessionNotBefore:A.newSessionBoundary()};
    batch.update(t.membershipRef,end);
    batch.update(t.teacherRef,end);
    await batch.commit();
    return {loginId:t.data.loginId,password,tempExpiresAt};
  }catch(error){throw safeFailure(error);}
}));

// Password gate enforced on the server, not merely on the dashboard.
async function teacherSelf(request){
  if(!request.auth)throw new HttpsError('unauthenticated','Sign in again.');
  const uid=request.auth.uid, membershipRef=MEMBERSHIP(uid);
  const m=(await membershipRef.get()).data();
  if(!m||m.role!=='teacher'||m.uid!==uid||m.active!==true||
     typeof m.ownerUid!=='string'||!m.ownerUid||m.ownerUid.includes('/')||m.ownerUid===uid)
    throw new HttpsError('permission-denied','Teacher account unavailable.');
  const teacherRef=TEACHER(m.ownerUid,uid);
  const [identity,teacher]=await Promise.all([auth.getUser(uid),teacherRef.get()]);
  const t=teacher.data();
  if(!t||t.uid!==uid||t.ownerUid!==m.ownerUid||t.active!==true||
     t.loginId!==m.loginId||m.loginId?.toLowerCase()+'@'+DOMAIN!==identity.email||
     !A.freshSession(request.auth.token,identity,m))
    throw new HttpsError('permission-denied','Account session expired. Sign in again or contact your owner.');
  if(m.mustChangePassword!==false&&m.tempExpiresAt!=null&&m.tempExpiresAt<=Date.now())
    throw new HttpsError('failed-precondition','Temporary password expired. Ask your owner to reset it.');
  return {uid,ownerUid:m.ownerUid,membershipRef,teacherRef,data:m};
}
api.eduTeacherBranding=onCall(opts,async request=>{
  const t=await teacherSelf(request);
  if(t.data.mustChangePassword!==false)throw new HttpsError('failed-precondition','Change the temporary password first.');
  return C.branding(db,t.ownerUid);
});
api.eduTeacherIdentity=onCall(opts,async request=>{
  const t=await teacherSelf(request);
  return {name:t.data.name,loginId:t.data.loginId,mustChangePassword:t.data.mustChangePassword!==false};
});
api.eduTeacherChangePassword=onCall(opts,async request=>{
  const password=failValidation(()=>A.validatePassword(request.data?.newPassword));
  const initial=await teacherSelf(request);
  return withTeacherMutationLock(initial,async()=>{
    const t=await teacherSelf(request);
    if(!A.recent(request.auth.token))throw new HttpsError('unauthenticated','Sign out and sign in again first.');
    const begin=db.batch(), block={mustChangePassword:true,credentialChanging:true};
    begin.update(t.membershipRef,block);begin.update(t.teacherRef,block);await begin.commit();
    try{
      await auth.updateUser(t.uid,{password});
      await auth.revokeRefreshTokens(t.uid);
      const end={mustChangePassword:false,tempExpiresAt:null,credentialChanging:false,sessionNotBefore:A.newSessionBoundary()};
      const batch=db.batch();batch.update(t.membershipRef,end);batch.update(t.teacherRef,end);await batch.commit();
      return {changed:true};
    }catch(e){throw safeFailure(e);}
  });
});

// Task 3: server-authorized teacher academic portal.
Object.assign(api, require('./teacher_portal')({
  onCall,HttpsError,opts,db,auth,withTeacherLock,failValidation
}));

// Task 4: student-friendly, institute-scoped login IDs.
Object.assign(api, require('./student_accounts')({
  onCall,onDocumentWritten,HttpsError,opts,db,auth,requireOwner,failValidation,maintenanceHooks
}));

// Day 5: weekly timetable, scoped announcements and opt-in fee reminders.
Object.assign(api,require('./erp_day5').register({
  onCall,onSchedule,HttpsError,opts,db,auth,requireOwner,failValidation
}));

// Day 6: owner-only versioned backups and non-destructive recovery.
Object.assign(api,require('./erp_backup')({onCall,HttpsError,opts,db,requireOwner}));

Object.assign(api,require('./institute_business')({onCall,HttpsError,opts,db,requireOwner,failValidation}));

return api;
};
