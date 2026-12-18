'use strict';
// Local demo project only; no production data or production credentials.
const assert=require('node:assert/strict'),crypto=require('node:crypto');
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
const tag=crypto.randomBytes(6).toString('hex'),pw=()=>crypto.randomBytes(16).toString('hex')+'Aa';
const {emailFor}=require('./student_identity');
const id=()=>db.collection('portal_internal').doc().id;
async function login(email,password){
 const r=await fetch(api,{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email,password,returnSecureToken:true})});
 assert.ok(r.ok,'Demo login failed');return (await r.json()).idToken;
}
async function call(name,token,data,expected){
 const r=await fetch(base+name,{method:'POST',headers:{'content-type':'application/json',authorization:'Bearer '+token},body:JSON.stringify({data})});
 const raw=await r.text();let j;try{j=JSON.parse(raw);}catch(_){throw Error(name+' returned non-JSON HTTP '+r.status+'. Restart the Functions emulator with Day 6 code.');}
 if(expected){assert.equal(j.error?.status,expected,name+' denial');return;}
 assert.ok(r.ok&&!j.error,name+': '+(j.error?.message??r.status));return j.result;
}
async function rawDenied(path,token,method='GET'){
 const r=await fetch(rest+path,{method,headers:{authorization:'Bearer '+token,'content-type':'application/json'},...(method==='PATCH'?{body:JSON.stringify({fields:{name:{stringValue:'Dummy'}}})}:{})});
 assert.equal(r.status,403,path+' must be denied');
}
async function owner(n,registered=true){
 const email='d6-'+tag+n+'@example.test',password=pw(),u=await auth.createUser({email,password}),ref=db.collection('users').doc(u.uid);
 if(registered)await ref.set({uid:u.uid,role:'admin',coachingName:'Demo Academy '+tag});
 return {uid:u.uid,ref,token:await login(email,password)};
}
async function main(){
 const a=await owner(1),b=await owner(2),unregistered=await owner(3,false);
 const coll=m=>a.ref.collection(m),student=(roll,name)=>({name,class:'Class 1',roll,subjects:['Math'],fees:10000,userId:a.uid});
 await coll('students').doc('s1').set(student(1,'Dummy A'));
 await coll('students').doc('s2').set(student(2,'Dummy B'));
 const hist={studentId:'s1',userId:a.uid,class:'Class 1',subject:'Math'};
 await coll('attendance').doc('a1').set({...hist,dateStr:'2026-12-01',status:'Present'});
 await coll('attendance').doc('a2').set({...hist,dateStr:'2026-11-01',status:'Present'});
 await coll('marks').doc('m1').set({...hist,examName:'Unit A',marks:80,totalMarks:100});
 await coll('fees').doc('f1').set({studentId:'s1',userId:a.uid,month:12,year:2026,paidAmount:2000});
 await rawDenied('users/'+unregistered.uid+'/students/dummy',unregistered.token,'PATCH');
 const first=await call('eduCreateBackup',a.token,{});assert.equal(first.total,6);
 await rawDenied('users/'+a.uid+'/erp_backups/'+first.id,a.token);
 await rawDenied('users/'+a.uid+'/erp_backups/'+first.id+'/students/s1',a.token);
 await call('eduListRecoveryStudents',b.token,{backupId:first.id,className:'Class 1'},'NOT_FOUND');
 await call('eduListBackups',unregistered.token,{},'PERMISSION_DENIED');
 const teacher=await call('eduCreateTeacher',a.token,{requestId:id(),name:'Dummy Teacher',classes:['Class 1'],subjects:['Math']});
 const tt=await login(teacher.loginId.toLowerCase()+'@login.edumanage.invalid',teacher.password);
 await call('eduCreateBackup',tt,{},'PERMISSION_DENIED');
 const learner=await call('eduCreateStudentAccount',a.token,{studentId:'s2'});
 const st=await login(emailFor(learner.loginId),learner.password);
 await call('eduListBackups',st,{},'PERMISSION_DENIED');
 console.log('PASS: owner-only snapshots, raw backup denial, role checks and cross-institute isolation');
 await call('eduRecoverStudent',a.token,{backupId:first.id,studentId:'s1'},'ALREADY_EXISTS');
 await coll('students').doc('s1').delete();
 await coll('students').doc('s3').set(student(1,'Duplicate roll'));
 await call('eduRecoverStudent',a.token,{backupId:first.id,studentId:'s1'},'FAILED_PRECONDITION');
 assert.equal((await coll('students').doc('s1').get()).exists,false);
 await coll('students').doc('s3').delete();
 await coll('attendance').doc('a1').update({status:'Absent'});
 await coll('marks').doc('m1').delete();
 await coll('fees').doc('newpay').set({studentId:'s1',userId:a.uid,month:11,year:2026,paidAmount:3000});
 const missing=await call('eduListRecoveryStudents',a.token,{backupId:first.id,className:'Class 1'});
 assert.deepEqual(missing.rows.map(r=>r.id),['s1']);
 const recovered=await call('eduRecoverStudent',a.token,{backupId:first.id,studentId:'s1'});
 assert.equal(recovered.restored,2); // missing student and marks only
 assert.equal((await coll('attendance').doc('a1').get()).data().status,'Absent');
 assert.equal((await coll('students').doc('s1').get()).data().pendingFees,5000);
 assert.equal((await coll('marks').doc('m1').get()).data().marks,80);
 assert.equal((await coll('students').doc('s2').get()).exists,true);
 // Recovery of a deleted learner must not silently reactivate linked login.
 await coll('students').doc('s2').delete();
 if(render){
   const job=await fetch('http://127.0.0.1:8787/internal/maintenance',{method:'POST',
     headers:{authorization:'Bearer '+process.env.ERP_MAINTENANCE_TOKEN}});
   assert.ok(job.ok,'Render maintenance failed: '+job.status);
 }
 const linked=db.collection('portal_internal').doc(a.uid).collection('student_accounts').doc('s2');
 for(let i=0;i<40;i++){
   const a2=(await linked.get()).data();
   if(a2?.archiveComplete===true&&a2.active===false)break;
   await new Promise(r=>setTimeout(r,500));
 }
 const disabled=(await linked.get()).data();
 assert.equal(disabled.archiveComplete,true,'Wait for linked account archive trigger');
 await call('eduRecoverStudent',a.token,{backupId:first.id,studentId:'s2'});
 assert.equal((await auth.getUser(disabled.uid)).disabled,true);
 assert.equal((await linked.get()).data().active,false);
 const second=await call('eduCreateBackup',a.token,{});
 assert.notEqual(first.id,second.id);
 await call('eduDeleteBackup',a.token,{backupId:second.id},'FAILED_PRECONDITION');
 await call('eduDeleteBackup',a.token,{backupId:first.id});
 assert.equal((await call('eduListBackups',a.token,{})).rows.length,1);
 assert.equal((await coll('students').doc('s1').get()).exists,true);
 console.log('PASS: duplicate roll denial, additive recovery, live ledger preserved, safe version removal');
 // Exercise the monthly query on an enabled student's authenticated dashboard.
 const c=await call('eduCreateStudentAccount',a.token,{studentId:'s1'});
 await call('eduSetStudentPermissions',a.token,{studentId:'s1',permissions:{viewAttendance:true,viewMarks:false,viewFees:false,viewNotices:false,viewTimetable:false}});
 const temp=await login(emailFor(c.loginId),c.password),newPw=pw();
 await call('eduStudentChangePassword',temp,{newPassword:newPw});
 await new Promise(r=>setTimeout(r,2200));
 const tok=await login(emailFor(c.loginId),newPw);
 const dec=await call('eduStudentDashboard',tok,{month:'2026-12'});
 const nov=await call('eduStudentDashboard',tok,{month:'2026-11'});
 assert.equal(dec.attendance.total,1);assert.equal(dec.attendance.absent,1);
 assert.equal(nov.attendance.total,1);assert.equal(nov.attendance.present,1);
 console.log('PASS: monthly attendance query returns only selected month');
}
main().catch(e=>{console.error(e.message);process.exitCode=1;});
