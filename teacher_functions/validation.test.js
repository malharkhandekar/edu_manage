'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const {validateCreate,makeCredentials,newPassword,isManaged,validateTeacherUid}=require('./validation');
const valid={name:'Test Teacher',classes:['Class 8'],subjects:['Math'],requestId:'ABCDEFGHIJKLMNOPQRST'};
test('teacher creation validates and removes duplicate classes',()=>{
  assert.deepEqual(validateCreate({...valid,classes:['Class 8','Class 8']}).classes,['Class 8']);
  for(const input of [{...valid,classes:['Class 99']},{...valid,subjects:['Fake']},{...valid,name:''},{...valid,requestId:'x'}])
    assert.throws(()=>validateCreate(input));
});
test('credentials use the matching Flutter ID namespace',()=>{
  const a=makeCredentials(), b=makeCredentials();
  assert.match(a.loginId,/^EDU-T-[A-Z0-9]{12}$/);
  assert.equal(a.email,a.loginId.toLowerCase()+'@login.edumanage.invalid');
  assert.notEqual(a.loginId,b.loginId);
  assert.equal(isManaged(a.email),true);
  assert.equal(isManaged('owner@example.com'),false);
  assert.match(newPassword(),/^[A-Za-z0-9_-]{24}$/);
});
test('teacher UID cannot inject another collection path',()=>{
  assert.equal(validateTeacherUid('ABCDEFGHIJKLMNOPQRST'),'ABCDEFGHIJKLMNOPQRST');
  assert.throws(()=>validateTeacherUid('../users/owner'));
});
