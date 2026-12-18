'use strict';
// Run ONLY against the demo project and localhost. Uses dummy records.
const assert=require('node:assert/strict');
const crypto=require('node:crypto');
const {emailFor}=require('./student_identity');
process.env.GCLOUD_PROJECT='demo-edumanage';
process.env.FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099';
process.env.FIRESTORE_EMULATOR_HOST='127.0.0.1:8080';
const {initializeApp}=require('firebase-admin/app');
const {getAuth}=require('firebase-admin/auth');
const {getFirestore}=require('firebase-admin/firestore');
initializeApp({projectId:'demo-edumanage'});
const auth=getAuth(),db=getFirestore();
const render=process.env.ERP_TEST_RENDER==='1';
const base=render?'http://127.0.0.1:8787/api/':'http://127.0.0.1:5001/demo-edumanage/asia-south1/';
const rest='http://127.0.0.1:8080/v1/projects/demo-edumanage/databases/(default)/documents/';
const identity='http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-key';
const wait=ms=>new Promise(r=>setTimeout(r,ms));
async function login(email,password,fail=false){
  const r=await fetch(identity,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email,password,returnSecureToken:true})});
  if(fail){assert.ok(!r.ok,'Archived or previous credentials still work');return;}
  assert.ok(r.ok,'Dummy login failed');return (await r.json()).idToken;
}
async function call(name,token,data,deny=false){
  const r=await fetch(base+name,{method:'POST',headers:{'content-type':'application/json',...(token?{authorization:'Bearer '+token}:{})},body:JSON.stringify({data})});
  const d=await r.json();
  if(deny){assert.ok(!r.ok&&['UNAUTHENTICATED','PERMISSION_DENIED','FAILED_PRECONDITION','NOT_FOUND'].includes(d.error?.status),name+' must deny');return;}
  assert.ok(r.ok&&!d.error,name+': '+(d.error?.message||r.status));return d.result;
}
async function raw(path,token,allow,method='GET',fields){
  const r=await fetch(rest+path,{method,headers:{'content-type':'application/json',...(token?{authorization:'Bearer '+token}:{})},...(fields?{body:JSON.stringify({fields})}:{})});
  assert.ok(allow?r.ok:r.status===403,path+' '+method+' ACL mismatch: '+r.status);
}
async function untilDisabled(uid){
  for(let i=0;i<40;i++){
    const u=await auth.getUser(uid);
    if(u.disabled)return;
    await wait(500);
  }
  assert.fail('Student deletion/archive trigger did not disable Firebase Auth within 20 seconds');
}
const randomPassword=()=>crypto.randomBytes(16).toString('hex')+'Aa';
async function run(){
  const tag=crypto.randomBytes(6).toString('hex');
  async function owner(n){
    const email='security-'+tag+'-'+n+'@example.test', password=randomPassword();
    const user=await auth.createUser({email,password});
    const ref=db.collection('users').doc(user.uid);
    await ref.set({uid:user.uid,role:'admin',coachingName:'Demo Coaching '+tag});
    for(const id of ['s1','s2','s3'])await ref.collection('students').doc(id).set({name:n+' '+id,class:'Class 1',roll:id,subjects:['Math'],fees:10000});
    await ref.collection('fees').doc('p1').set({studentId:'s1',amount:3000});
    return {uid:user.uid,ref,token:await login(email,password)};
  }
  const a=await owner(1), b=await owner(2);
  const pa='users/'+a.uid+'/',pb='users/'+b.uid+'/';
  await raw(pa+'students/s1',a.token,true);
  await raw(pb+'students/s1',a.token,false);
  await raw(pa+'students/s1',b.token,false);
  await raw(pa+'students/s1',null,false);
  await raw(pb+'students/s1',a.token,false,'PATCH',{name:{stringValue:'Tampered'}});
  await raw('portal_internal/'+a.uid,a.token,false,'PATCH',{createdCount:{integerValue:'0'}});
  await raw('portal_institute_codes/CC',a.token,false,'PATCH',{ownerUid:{stringValue:a.uid}});
  await raw('users/'+a.uid,a.token,false,'PATCH',{uid:{stringValue:b.uid},role:{stringValue:'admin'}});
  const teacher=await call('eduCreateTeacher',a.token,{requestId:db.collection('portal_access').doc().id,name:'Dummy teacher',classes:['Class 1'],subjects:['Math']});
  const te=teacher.loginId.toLowerCase()+'@login.edumanage.invalid';
  const temp=await login(te,teacher.password);
  const settings={uid:teacher.uid,classes:['Class 1'],subjects:['Math'],permissions:{viewStudents:true,manageAttendance:true,manageMarks:true}};
  await call('eduSetTeacherPermissions',a.token,settings);
  await call('eduSetTeacherPermissions',b.token,settings,true);
  await call('eduSetTeacherPermissions',temp,settings,true);
  const scope={mode:'roster',className:'Class 1'};
  await call('eduTeacherLoad',temp,scope,true);
  await raw('portal_access/'+teacher.uid,temp,true);
  await raw('portal_access/'+teacher.uid,temp,false,'PATCH',{mustChangePassword:{booleanValue:false}});
  await raw(pa+'fees/p1',temp,false);
  await raw(pa+'students/s1',temp,false);
  await raw(pb+'students/s1',temp,false);
  await raw('users/'+teacher.uid,temp,false,'PATCH',{uid:{stringValue:teacher.uid},role:{stringValue:'admin'}});
  const newTeacher=randomPassword();
  await call('eduTeacherChangePassword',temp,{newPassword:newTeacher});
  await call('eduTeacherLoad',temp,scope,true);
  await wait(2100);
  let tt=await login(te,newTeacher);
  assert.equal((await call('eduTeacherLoad',tt,scope)).rows.length,3);
  await call('eduTeacherLoad',tt,{...scope,className:'Class 2'},true);
  const reset=await call('eduResetTeacherPassword',a.token,{uid:teacher.uid});
  await call('eduTeacherLoad',tt,scope,true);
  await wait(2100);
  await login(te,newTeacher,true);
  tt=await login(te,reset.password);
  await call('eduTeacherLoad',tt,scope,true);
  console.log('PASS: teacher password gate, reset/revocation, role and permissions');

  // Bulk generation UI uses these same idempotent owner-only calls sequentially.
  const one=await call('eduCreateStudentAccount',a.token,{studentId:'s1'});
  const two=await call('eduCreateStudentAccount',a.token,{studentId:'s2'});
  const three=await call('eduCreateStudentAccount',a.token,{studentId:'s3'});
  const foreign=await call('eduCreateStudentAccount',b.token,{studentId:'s1'});
  assert.equal(new Set([one.loginId,two.loginId,three.loginId,foreign.loginId]).size,4);
  assert.equal((await call('eduCreateStudentAccount',a.token,{studentId:'s1'})).password,null);
  const st=await login(emailFor(one.loginId),one.password);
  const bt=await login(emailFor(foreign.loginId),foreign.password);
  const uid=(await auth.getUserByEmail(emailFor(one.loginId))).uid;
  const uid2=(await auth.getUserByEmail(emailFor(two.loginId))).uid;
  await raw(pa+'students/s1',st,false);
  await raw(pa+'fees/p1',st,false);
  await raw(pb+'students/s1',st,false);
  await raw('portal_access/'+uid2,st,false);
  await raw('portal_access/'+uid,st,false,'PATCH',{active:{booleanValue:true}});
  await raw('portal_access/'+uid,bt,false);
  await call('eduListStudentAccounts',st,{className:'Class 1'},true);
  await call('eduArchiveStudentLogin',st,{studentId:'s1'},true);
  await call('eduRepairStudentLogins',st,{},true);
  await call('eduStudentDashboard',st,{month:'2026-12'},true);
  // Same student record ID belongs independently to each institute.
  await call('eduArchiveStudentLogin',b.token,{studentId:'s1'});
  assert.equal((await auth.getUser(uid)).disabled,false);
  await call('eduArchiveStudentLogin',a.token,{studentId:'s1'});
  await untilDisabled(uid);
  await call('eduStudentIdentity',st,{},true);
  await login(emailFor(one.loginId),one.password,true);
  assert.ok((await a.ref.collection('fees').doc('p1').get()).exists);
  // Render does not receive Firestore triggers. Test immediate data-access denial,
  // then authenticated scheduled maintenance (the same endpoint used by the job).
  async function maintain(){
    if(!render)return;
    const r=await fetch('http://127.0.0.1:8787/internal/maintenance',{method:'POST',
      headers:{authorization:'Bearer '+process.env.ERP_MAINTENANCE_TOKEN}});
    assert.ok(r.ok,'Render maintenance failed: '+r.status);
  }
  await a.ref.collection('students').doc('s2').delete();
  if(render){
    const stale=await login(emailFor(two.loginId),two.password);
    await call('eduStudentIdentity',stale,{},true);
    await maintain();
  }
  await untilDisabled(uid2);
  const uid3=(await auth.getUserByEmail(emailFor(three.loginId))).uid;
  await a.ref.collection('students').doc('s3').update({archived:true});
  if(render){
    const stale=await login(emailFor(three.loginId),three.password);
    await call('eduStudentIdentity',stale,{},true);
    await maintain();
  }
  await untilDisabled(uid3);
  await call('eduSetStudentActive',a.token,{studentId:'s3',active:true},true);
  const repair=await call('eduRepairStudentLogins',a.token,{});
  assert.equal(repair.remaining,0);
  console.log('PASS: student isolation, idempotent generation, private rule boundaries, archive/deletion and history preservation');
}
run().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(()=>db.terminate());
