'use strict';
// Demo localhost only. Creates disposable dummy records.
const assert=require('node:assert/strict'),crypto=require('node:crypto');
const {emailFor}=require('./student_identity');
process.env.GCLOUD_PROJECT='demo-edumanage';
process.env.FIREBASE_AUTH_EMULATOR_HOST='127.0.0.1:9099';
process.env.FIRESTORE_EMULATOR_HOST='127.0.0.1:8080';
const {initializeApp}=require('firebase-admin/app'),{getAuth}=require('firebase-admin/auth'),{getFirestore}=require('firebase-admin/firestore');
initializeApp({projectId:'demo-edumanage'});
const auth=getAuth(),db=getFirestore();
const render=process.env.ERP_TEST_RENDER==='1';
const base=render?'http://127.0.0.1:8787/api/':'http://127.0.0.1:5001/demo-edumanage/asia-south1/';
const api='http://127.0.0.1:9099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword?key=demo-key';
const rest='http://127.0.0.1:8080/v1/projects/demo-edumanage/databases/(default)/documents/';
const pw=()=>crypto.randomBytes(16).toString('hex')+'Aa';
const id=()=>db.collection('portal_internal').doc().id;
const wait=()=>new Promise(r=>setTimeout(r,2200));
async function login(email,password){
 const r=await fetch(api,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email,password,returnSecureToken:true})});
 assert.ok(r.ok,'Demo sign-in failed');return (await r.json()).idToken;
}
async function call(name,token,data,expected){
 const r=await fetch(base+name,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token},body:JSON.stringify({data})});
 const raw=await r.text();let out;
 try{out=JSON.parse(raw);}catch(_){throw new Error(name+' returned non-JSON HTTP '+r.status+'. Restart the Functions emulator with Day 5 code.');}
 if(expected){assert.equal(out.error?.status,expected,name+' denial');return;}
 assert.ok(r.ok&&!out.error,name+': '+(out.error?.message??r.status));return out.result;
}
async function rawDenied(path,token){
 const r=await fetch(rest+path,{headers:{authorization:'Bearer '+token}});assert.equal(r.status,403,path+' direct access must be denied');
}
async function run(){
 const tag=crypto.randomBytes(5).toString('hex');
 async function owner(n){
  const email='day5-'+tag+'-'+n+'@example.test',password=pw(),u=await auth.createUser({email,password}),ref=db.collection('users').doc(u.uid);
  await ref.set({uid:u.uid,role:'admin',coachingName:'Demo Academy '+tag});
  for(const sid of ['s1','s2'])await ref.collection('students').doc(sid).set({name:'Dummy '+sid,roll:sid,class:'Class 1',subjects:['Math'],fees:10000});
  await ref.collection('fees').doc('paid').set({studentId:'s1',paidAmount:3000,month:12,year:2026,userId:u.uid});
  await ref.collection('fees').doc('paid2').set({studentId:'s2',paidAmount:10000,month:12,year:2026,userId:u.uid});
  return {uid:u.uid,ref,token:await login(email,password)};
 }
 const a=await owner(1),b=await owner(2);
 const teacher=await call('eduCreateTeacher',a.token,{requestId:id(),name:'Demo Teacher',classes:['Class 1'],subjects:['Math']});
 const te=teacher.loginId.toLowerCase()+'@login.edumanage.invalid',temp=await login(te,teacher.password);
 const settings={uid:teacher.uid,classes:['Class 1'],subjects:['Math'],permissions:{viewStudents:true,manageAttendance:true,manageMarks:true,manageTimetable:true,sendNotifications:true}};
 await call('eduSetTeacherPermissions',a.token,settings);
 await call('eduListTimetable',temp,{className:'Class 1'},'PERMISSION_DENIED');
 const newPw=pw();await call('eduTeacherChangePassword',temp,{newPassword:newPw});await wait();
 const tt=await login(te,newPw);
 const slot={id:id(),version:null,className:'Class 1',subject:'Math',day:'Monday',start:'09:00',end:'10:00',teacherUid:teacher.uid,room:'Room A'};
 await call('eduSaveTimetable',a.token,slot);
 await call('eduSaveTimetable',a.token,{...slot,id:id(),start:'09:30',end:'10:30'},'ALREADY_EXISTS');
 await call('eduSaveTimetable',tt,{...slot,id:id(),className:'Class 2'},'PERMISSION_DENIED');
 await call('eduSaveTimetable',tt,{...slot,id:id(),subject:'English',start:'10:00',end:'11:00'},'PERMISSION_DENIED');
 const read=await call('eduListTimetable',tt,{className:'Class 1'});
 assert.equal(read.rows.length,1);assert.equal(read.rows[0].canEdit,true);
 await call('eduSaveTimetable',tt,{...slot,version:1,start:'08:30'});
 await call('eduSaveTimetable',tt,{...slot,version:1},'ABORTED');
 assert.equal((await call('eduListTimetable',b.token,{className:'Class 1'})).rows.length,0);
 await rawDenied('users/'+a.uid+'/erp_timetable/'+slot.id,tt);
 await rawDenied('users/'+a.uid+'/erp_timetable/'+slot.id,a.token);
 const noTeacher={...slot,id:id(),teacherUid:null,start:'11:00',end:'12:00'};
 await call('eduSaveTimetable',a.token,noTeacher);
 await call('eduDeleteTimetable',tt,{id:noTeacher.id,version:1,className:'Class 1'},'PERMISSION_DENIED');
 await call('eduDeleteTimetable',a.token,{id:noTeacher.id,version:1,className:'Class 1'});
 console.log('PASS: weekly timetable, teacher scope, conflicts, stale versions and isolated institutes');
 const flags={viewAttendance:true,viewMarks:true,viewFees:true,viewNotices:true,viewTimetable:true};
 async function student(root,sid){
  const c=await call('eduCreateStudentAccount',root.token,{studentId:sid});
  await call('eduSetStudentPermissions',root.token,{studentId:sid,permissions:flags});
  const tok=await login(emailFor(c.loginId),c.password),pass=pw();
  await call('eduStudentChangePassword',tok,{newPassword:pass});await wait();
  return login(emailFor(c.loginId),pass);
 }
 const st=await student(a,'s1'),st2=await student(a,'s2'),other=await student(b,'s1');
 const month={month:'2026-12'};
 const announce={requestId:id(),className:'Class 1',studentId:null,title:'Class update',message:'Bring your notebook.'};
 await call('eduSendAnnouncement',tt,announce);
 const duplicate=await call('eduSendAnnouncement',tt,announce);assert.equal(duplicate.duplicate,true);
 await call('eduSendAnnouncement',tt,{...announce,requestId:id(),className:'Class 2'},'PERMISSION_DENIED');
 await call('eduSendAnnouncement',tt,{...announce,requestId:id(),studentId:'s1',title:'Private message'});
 await call('eduSendAnnouncement',st,{...announce,requestId:id()},'PERMISSION_DENIED');
 const dashboard=await call('eduStudentDashboard',st,month),dash2=await call('eduStudentDashboard',st2,month),foreign=await call('eduStudentDashboard',other,month);
 assert.equal(dashboard.timetable.length,1);assert.equal(dashboard.timetable[0].teacherUid,undefined);
 assert.ok(dashboard.notices.some(n=>n.title==='Private message'));
 assert.ok(dashboard.notices.some(n=>n.title==='Class update'));
 assert.ok(dash2.notices.some(n=>n.title==='Class update'));
 assert.ok(!dash2.notices.some(n=>n.title==='Private message'));
 assert.equal(foreign.notices.length,0);assert.equal(foreign.timetable.length,0);
 await rawDenied('users/'+a.uid+'/erp_timetable/'+slot.id,st);
 await call('eduSetStudentPermissions',a.token,{studentId:'s1',permissions:{...flags,viewTimetable:false,viewNotices:false}});
 const reduced=await call('eduStudentDashboard',st,month);
 assert.equal(reduced.timetable,undefined);assert.equal(reduced.notices,undefined);
 await call('eduSetStudentPermissions',a.token,{studentId:'s1',permissions:flags});
 await call('eduSetTeacherPermissions',a.token,{...settings,permissions:{...settings.permissions,sendNotifications:false,manageTimetable:false}});
 await call('eduListTimetable',tt,{className:'Class 1'},'PERMISSION_DENIED');
 await call('eduSendAnnouncement',tt,{...announce,requestId:id()},'PERMISSION_DENIED');
 console.log('PASS: class announcements, private messages, student read-only scope and revocation');
 const before=await call('eduRunFeeReminder',a.token,{studentId:'s1'});assert.equal(before.result,'disabled');
 await call('eduSetFeeReminderSettings',tt,{enabled:true},'PERMISSION_DENIED');
 await call('eduSetFeeReminderSettings',a.token,{enabled:true});
 const sent=await call('eduRunFeeReminder',a.token,{studentId:'s1'});assert.equal(sent.result,'sent');
 const twice=await call('eduRunFeeReminder',a.token,{studentId:'s1'});assert.equal(twice.result,'duplicate');
 const paid=await call('eduRunFeeReminder',a.token,{studentId:'s2'});assert.equal(paid.result,'skipped');
 const after=await call('eduStudentDashboard',st,month);
 assert.ok(after.notices.some(n=>n.kind==='feeReminder'&&n.message.includes('7000')));
 await call('eduSetStudentPermissions',a.token,{studentId:'s1',permissions:{...flags,viewFees:false}});
 const hidden=await call('eduStudentDashboard',st,month);assert.ok(!hidden.notices.some(n=>n.kind==='feeReminder'));
 await call('eduSetFeeReminderSettings',a.token,{enabled:false});
 assert.equal((await call('eduRunFeeReminder',a.token,{studentId:'s1'})).result,'disabled');
 console.log('PASS: opt-in, private ledger-based weekly reminders, duplicate prevention and paid students skipped');
}
run().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(()=>db.terminate());
