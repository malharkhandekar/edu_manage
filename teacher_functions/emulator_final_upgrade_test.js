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
 await call('eduGetInstituteSettings',unregistered.token,{},'PERMISSION_DENIED');
 const c=await call('eduSaveInstituteSettings',a.token,{classes:['JEE 2027'],subjects:['Physics','संस्कृत'],academicYear:'2026-2027'});
 assert.ok(c.classes.includes('JEE 2027'));
 assert.ok(!(await call('eduGetInstituteSettings',b.token,{})).classes.includes('JEE 2027'));
 const requestId=id(),rows=[{name:'Sample',parent:'Parent',phone:'9876543210',class:'JEE 2027',subjectFees:{Physics:5000},discount:500}];
 const result=await call('eduImportStudents',a.token,{requestId,rows});
 assert.equal(result.imported,1);
 assert.deepEqual(await call('eduImportStudents',a.token,{requestId,rows}),result);
 await call('eduImportStudents',a.token,{requestId:id(),rows},'INVALID_ARGUMENT');
 assert.equal((await b.ref.collection('students').get()).size,0);
 const studentId=result.ids[0],ref=a.ref.collection('students').doc(studentId);
 assert.equal((await ref.get()).data().pendingFees,4500);
 await a.ref.collection('marks').doc('historic').set({studentId,userId:a.uid,class:'JEE 2027',subject:'Physics',examName:'Old exam',marks:80,totalMarks:100});
 await call('eduPromoteStudents',a.token,{requestId:id(),ids:[studentId],from:'JEE 2027',to:'Class 10',year:'2026-2027'});
 assert.equal((await ref.get()).data().class,'Class 10');
 assert.equal((await a.ref.collection('marks').doc('historic').get()).data().marks,80);
 const admission=id();
 await call('eduSaveAdmission',a.token,{requestId:admission,name:'New enquiry',parent:'Guardian',phone:'9876543211',class:'JEE 2027',note:'Test'});
 const enrol=await call('eduEnrollAdmission',a.token,{id:admission,subjectFees:{Physics:1200},discount:0});
 assert.equal((await call('eduEnrollAdmission',a.token,{id:admission,subjectFees:{Physics:1200}})).studentId,enrol.studentId);
 const expense={requestId:id(),kind:'expense',label:'Rent',date:'2026-12-19',amount:2500};
 await call('eduRecordExpense',a.token,expense);await call('eduRecordExpense',a.token,expense);
 assert.equal((await call('eduListExpenses',a.token,{month:'2026-12'})).total,2500);
 assert.equal((await call('eduListExpenses',b.token,{month:'2026-12'})).total,0);
 await call('eduRequestSubscription',a.token,{plan:'pro',active:true});
 assert.equal((await call('eduGetSubscription',a.token,{})).paymentsEnabled,false);
 await rawDenied('users/'+a.uid+'/erp_subscription/entitlement',a.token,'PATCH');
 await rawDenied('users/'+b.uid+'/students/'+studentId,a.token);
 const teacher=await call('eduCreateTeacher',a.token,{name:'Teacher',classes:['JEE 2027'],subjects:['Physics'],requestId:id()});
 const tt=await login(teacher.loginId.toLowerCase()+'@login.edumanage.invalid',teacher.password);
 await call('eduGetInstituteSettings',tt,{},'PERMISSION_DENIED');
 await call('eduListExpenses',tt,{month:'2026-12'},'PERMISSION_DENIED');
 await call('eduImportStudents',tt,{requestId:id(),rows},'PERMISSION_DENIED');
 console.log('PASS: custom catalog, atomic import, replay, promotion history, admission conversion, ledger, plan security and institute isolation');
}
main().catch(e=>{console.error(e.message);process.exitCode=1;}).finally(()=>db.terminate());
