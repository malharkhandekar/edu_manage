'use strict';
// Optional integration check. ONLY against the isolated local demo emulator.
// Creates dummy owner/teacher/students, never touches the live Firebase project.
const assert=require('node:assert/strict');
const crypto=require('node:crypto');
process.env.GCLOUD_PROJECT='demo-edumanage';
process.env.FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099';
process.env.FIRESTORE_EMULATOR_HOST='127.0.0.1:8080';
const {initializeApp}=require('firebase-admin/app');
const {getAuth}=require('firebase-admin/auth');
const {getFirestore}=require('firebase-admin/firestore');
const project='demo-edumanage';
initializeApp({projectId:project});
const auth=getAuth(), db=getFirestore();
const fnBase='http://127.0.0.1:5001/'+project+'/asia-south1/';
const authBase='http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-key';
const restBase='http://127.0.0.1:8080/v1/projects/'+project+'/databases/(default)/documents/';
async function login(email,password){
 const res=await fetch(authBase,{method:'POST',headers:{'content-type':'application/json'},
  body:JSON.stringify({email,password,returnSecureToken:true})});
 const out=await res.json();assert.ok(res.ok,'Dummy emulator login failed');
 return out.idToken;
}
async function call(name,token,data,expected){
 const res=await fetch(fnBase+name,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token},
  body:JSON.stringify({data})});
 const out=await res.json();
 if(expected){assert.equal(out.error?.status,expected,name+' denial');return;}
 assert.ok(res.ok && !out.error,name+': '+(out.error?.message??res.status));
 return out.result;
}
async function run(){
 const tag=crypto.randomBytes(5).toString('hex');
 const password=crypto.randomBytes(18).toString('base64url');
 const email='erp-test-'+tag+'@example.test';
 const owner=await auth.createUser({email,password});
 const ref=db.collection('users').doc(owner.uid);
 await ref.set({uid:owner.uid,role:'admin',name:'Demo owner'});
 const token=await login(email,password);
 const otherEmail='erp-other-'+tag+'@example.test';
 const other=await auth.createUser({email:otherEmail,password});
 await db.collection('users').doc(other.uid).set({uid:other.uid,role:'admin'});
 const otherToken=await login(otherEmail,password);
 const c=await call('eduCreateTeacher',token,{requestId:db.collection('portal_access').doc().id,
  name:'Demo teacher',classes:['Class 1'],subjects:['Math']});
 assert.ok(c.loginId&&c.password);
 let teacher=await login(c.loginId.toLowerCase()+'@login.edumanage.invalid',c.password);
 const sid='studentA', sid2='studentB', sid3='studentC';
 await ref.collection('students').doc(sid).set({name:'Dummy Math',roll:1,class:'Class 1',subjects:['Math'],fees:10000,phone:'0000000000'});
 await ref.collection('students').doc(sid2).set({name:'Dummy Science',roll:2,class:'Class 1',subjects:['Science']});
 await ref.collection('students').doc(sid3).set({name:'Dummy Other',roll:1,class:'Class 2',subjects:['Math']});
 const scope={mode:'attendance',className:'Class 1',subject:'Math',date:'2026-12-18'};
 const settings={uid:c.uid,classes:['Class 1'],subjects:['Math'],permissions:{viewStudents:true,manageAttendance:true,manageMarks:true}};
 await call('eduTeacherLoad',teacher,scope,'PERMISSION_DENIED');
 await call('eduSetTeacherPermissions',otherToken,settings,'PERMISSION_DENIED');
 await call('eduSetTeacherPermissions',teacher,settings,'PERMISSION_DENIED');
 await call('eduSetTeacherPermissions',token,settings);
 await call('eduTeacherLoad',teacher,scope,'PERMISSION_DENIED');
 const newPassword=crypto.randomBytes(20).toString('hex')+'Ab';
 await call('eduTeacherChangePassword',teacher,{newPassword});
 await new Promise(r=>setTimeout(r,2100));
 teacher=await login(c.loginId.toLowerCase()+'@login.edumanage.invalid',newPassword);
 const roster=await call('eduTeacherLoad',teacher,{mode:'roster',className:'Class 1'});
 assert.equal(roster.rows.length,2);
 assert.deepEqual(Object.keys(roster.rows[0]).sort(),['id','name','roll']);
 const att=await call('eduTeacherLoad',teacher,scope);
 assert.equal(att.rows.length,1);assert.equal(att.rows[0].id,sid);assert.equal(att.rows[0].version,null);
 await call('eduTeacherLoad',teacher,{...scope,className:'Class 2'},'PERMISSION_DENIED');
 await call('eduTeacherLoad',teacher,{...scope,subject:'Science'},'PERMISSION_DENIED');
 const direct=await fetch(restBase+'users/'+owner.uid+'/students/'+sid,{headers:{authorization:'Bearer '+teacher}});
 assert.equal(direct.status,403,'Raw student docs must not be readable by teachers');
 await call('eduTeacherSave',teacher,{...scope,edits:[{id:sid2,version:null,status:'Present'}]},'PERMISSION_DENIED');
 await call('eduTeacherSave',teacher,{...scope,edits:[{id:sid,version:null,status:'Present'}]});
 const attId=owner.uid+'_'+sid+'_2026-12-18_Math';
 const saved=await ref.collection('attendance').doc(attId).get();assert.equal(saved.data().status,'Present');
 await call('eduTeacherSave',teacher,{...scope,edits:[{id:sid,version:null,status:'Absent'}]},'ABORTED');
 const mark={mode:'marks',className:'Class 1',subject:'Math',examName:'Unit 1'};
 await call('eduTeacherSave',teacher,{...mark,edits:[{id:sid,version:null,marks:101,totalMarks:100}]},'INVALID_ARGUMENT');
 await call('eduTeacherSave',teacher,{...mark,edits:[{id:sid,version:null,marks:80,totalMarks:100}]});
 const m=await ref.collection('marks').doc(owner.uid+'_'+sid+'_Class_1_Math_Unit_1').get();
 assert.equal(m.data().marks,80);assert.equal(m.data().percentage,80);
 await call('eduSetTeacherPermissions',token,{...settings,permissions:{viewStudents:false,manageAttendance:false,manageMarks:false}});
 await call('eduTeacherLoad',teacher,scope,'PERMISSION_DENIED');
 await call('eduTeacherSave',teacher,{...mark,edits:[{id:sid,version:null,marks:90,totalMarks:100}]},'PERMISSION_DENIED');
 await call('eduSetTeacherPermissions',token,settings);
 await call('eduSetTeacherActive',token,{uid:c.uid,active:false});
 // On a disabled token the callable framework may reject the token OR our
 // membership/identity guard may deny it. Either failure is correct.
 const disabled=await fetch(fnBase+'eduTeacherLoad',{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+teacher},body:JSON.stringify({data:scope})});
 assert.ok(!disabled.ok,'Disabled teacher must not read data');
 console.log('PASS: permissions, tenant isolation, private records, attendance, marks, stale edits and disable checks.');
}
run().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(()=>db.terminate());
