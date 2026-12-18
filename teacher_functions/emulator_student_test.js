'use strict';
// Only isolated demo emulator: never targets live Firebase.
const assert=require('node:assert/strict');
const crypto=require('node:crypto');
process.env.GCLOUD_PROJECT='demo-edumanage';
process.env.FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099';
process.env.FIRESTORE_EMULATOR_HOST='127.0.0.1:8080';
const {initializeApp}=require('firebase-admin/app');
const {getAuth}=require('firebase-admin/auth');
const {getFirestore}=require('firebase-admin/firestore');
const {emailFor}=require('./student_identity');
const projectId='demo-edumanage';
initializeApp({projectId});
const auth=getAuth(),db=getFirestore();
const functions='http://127.0.0.1:5001/'+projectId+'/asia-south1/';
const loginUrl='http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-key';
const rest='http://127.0.0.1:8080/v1/projects/'+projectId+'/databases/(default)/documents/';
async function login(email,password,expectFailure=false){
 const r=await fetch(loginUrl,{method:'POST',headers:{'content-type':'application/json'},
  body:JSON.stringify({email,password,returnSecureToken:true})});
 if(expectFailure){assert.equal(r.ok,false,'Old or disabled password must fail');return;}
 const j=await r.json();assert.ok(r.ok,'Demo login failed');return j.idToken;
}
async function call(name,token,data,expected){
 const r=await fetch(functions+name,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token},body:JSON.stringify({data})});
 const j=await r.json();
 if(expected){assert.ok(expected.includes(j.error?.status),name+' expected denial, got '+j.error?.status);return;}
 assert.ok(r.ok&&!j.error,name+': '+(j.error?.message??r.status));
 return j.result;
}
async function run(){
 const tag=crypto.randomBytes(6).toString('hex'),pw=crypto.randomBytes(20).toString('base64url');
 async function owner(n){
   const email='student-demo-'+tag+'-'+n+'@example.test';
   const u=await auth.createUser({email,password:pw});
   // Two separate institutes with identical requested initials.
   const ref=db.collection('users').doc(u.uid);
   const name='Demo'+tag+' Coaching Classes';
   await ref.set({uid:u.uid,role:'admin',coachingName:name});
   const token=await login(email,pw);
   await ref.collection('students').doc('test-student').set({name:'Malhar',roll:1,class:'Class 1',fees:11000});
   await ref.collection('students').doc('other-student').set({name:'Malhar',roll:1,class:'Class 2',fees:22000});
   return {u,token,ref};
 }
 const a=await owner(1), b=await owner(2);
 const data={studentId:'test-student'};
 await call('eduCreateStudentAccount',a.token,{studentId:'missing'},['NOT_FOUND']);
 const p1=await call('eduCreateStudentAccount',a.token,data);
 const duplicate=await call('eduCreateStudentAccount',a.token,data);
 assert.equal(duplicate.loginId,p1.loginId);assert.equal(duplicate.password,null);
 const p2=await call('eduCreateStudentAccount',a.token,{studentId:'other-student'});
 assert.notEqual(p2.loginId,p1.loginId);assert.equal(p2.prn,'0002');
 const other=await call('eduCreateStudentAccount',b.token,data);
 assert.notEqual(other.loginId,p1.loginId);assert.equal(other.prn,'0001');
 const email=emailFor(p1.loginId);
 let token=await login(email,p1.password);
 await call('eduListStudentAccounts',token,{className:'Class 1'},['PERMISSION_DENIED']);
 const profile=await call('eduStudentIdentity',token,{});
 assert.equal(profile.loginId,p1.loginId);assert.equal(profile.mustChangePassword,true);
 assert.equal(profile.fees,undefined);
 const raw=await fetch(rest+'users/'+a.u.uid+'/students/test-student',{headers:{authorization:'Bearer '+token}});
 assert.equal(raw.status,403);
 await call('eduStudentChangePassword',token,{newPassword:'0001'},['INVALID_ARGUMENT']);
 const replacement='KiteRiverMango'+crypto.randomBytes(3).toString('hex');
 await call('eduStudentChangePassword',token,{newPassword:replacement});
 await new Promise(r=>setTimeout(r,2100));
 await login(email,p1.password,true);
 token=await login(email,replacement);
 const changed=await call('eduStudentIdentity',token,{});
 assert.equal(changed.mustChangePassword,false);
 await a.ref.collection('students').doc('test-student').update({name:'Renamed',roll:10,class:'Class 3'});
 const after=await call('eduStudentIdentity',token,{});
 assert.equal(after.loginId,p1.loginId);assert.equal(after.className,'Class 3');
 await call('eduSetStudentActive',a.token,{...data,active:false});
 await call('eduStudentIdentity',token,{},['PERMISSION_DENIED','UNAUTHENTICATED']);
 await login(email,replacement,true);
 await call('eduSetStudentActive',a.token,{...data,active:true});
 const reset=await call('eduResetStudentPassword',a.token,data);
 await new Promise(r=>setTimeout(r,2100));
 assert.equal(reset.loginId,p1.loginId);
 await login(email,replacement,true);
 token=await login(email,reset.password);
 await a.ref.collection('students').doc('test-student').delete();
 await call('eduStudentIdentity',token,{},['PERMISSION_DENIED','UNAUTHENTICATED']);
 console.log('PASS: unique institute codes, permanent PRN, no duplicate accounts, password change, reset, disabled accounts and deleted students.');
}
run().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(()=>db.terminate());
