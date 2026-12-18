'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const A=require('./account_security');
const P=require('./portal_policy');
const S=require('./student_identity');
const time=Math.floor(Date.now()/1000);
const auth={uid:'u',email:'teacher@example.test',disabled:false,tokensValidAfterTime:new Date((time-10)*1000).toISOString()};
const token={email:auth.email,auth_time:time};
test('reject stale, disabled, wrong-email and password-transition sessions',()=>{
  assert.ok(A.freshSession(token,auth));
  assert.ok(!A.freshSession(token,auth,{sessionNotBefore:time+1}));
  assert.ok(!A.freshSession(token,auth,{credentialChanging:true}));
  assert.ok(!A.freshSession(token,{...auth,disabled:true}));
  assert.ok(!A.freshSession({...token,email:'other@example.test'},auth));
  assert.ok(!A.freshSession({...token,auth_time:time-20},auth));
  assert.ok(!A.freshSession({email:auth.email},auth));
  assert.ok(A.recent(token));assert.ok(!A.recent({...token,auth_time:time-1000}));
});
test('teacher temporary credentials never authorize academic access',()=>{
  assert.ok(!A.teacherReady({active:true,mustChangePassword:true}));
  assert.ok(!A.teacherReady({active:true}));
  assert.ok(!A.teacherReady({active:true,mustChangePassword:false,credentialChanging:true}));
  assert.ok(A.teacherReady({active:true,mustChangePassword:false}));
  assert.throws(()=>A.validatePassword('0001'));
});
test('deleted and archived learners are not eligible for teacher access',()=>{
  const scope={mode:'roster',className:'Class 1'};
  for(const s of [null,{class:'Class 1',archived:true},{class:'Class 1',isArchived:true},{class:'Class 1',status:'archived'}]){
    assert.ok(A.archived(s));assert.ok(!P.eligible(s,scope));
  }
  assert.ok(P.eligible({class:'Class 1'},scope));
});
test('student portal rejects archived records and account transitions',()=>{
  const id=S.studentAlias('Dummy Student',1,'MA');
  const m={uid:'student1',ownerUid:'owner1',studentId:'record1',role:'student',active:true,loginId:id.loginId};
  const a={uid:'student1',studentId:'record1',loginId:id.loginId,status:'ready',active:true};
  const ok=(member,index,student)=>S.profileForStudent('student1',id.email,member,index,student);
  assert.ok(ok(m,a,{name:'Dummy'}));
  assert.ok(!ok(m,a,{archived:true}));
  assert.ok(!ok({...m,archived:true},a,{name:'Dummy'}));
  assert.ok(!ok(m,{...a,credentialChanging:true},{name:'Dummy'}));
  assert.ok(!ok({...m,credentialChanging:true},a,{name:'Dummy'}));
  assert.ok(!ok(m,{...a,archived:true},{name:'Dummy'}));
});
