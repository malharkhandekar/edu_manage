'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const I=require('./student_identity');
test('coaching names produce short codes',()=>{
 assert.equal(I.instituteBase('Krishna Coaching Classes'),'KCC');
 assert.equal(I.instituteBase('Renukai Coaching Classes'),'RCC');
 assert.equal(I.instituteBase('Malhar Academy'),'MA');
 assert.equal(I.instituteBase('कृष्णा क्लासेस'),'EI');
});
test('student PRN is padded and alias is isolated by institute code',()=>{
 const a=I.studentAlias('Malhar Khandekar',1,'MA');
 assert.deepEqual(a,{loginId:'malhar.0001@MA',prn:'0001',email:'s.malhar.0001.ma@login.edumanage.invalid'});
 assert.equal(I.studentAlias('Malhar',2,'MA').loginId,'malhar.0002@MA');
 assert.equal(I.studentAlias('Malhar',1,'MA2').loginId,'malhar.0001@MA2');
 assert.equal(I.studentAlias('मल्हार',1,'MA').loginId,'student.0001@MA');
 assert.throws(()=>I.studentAlias('Malhar',0,'MA'));
 assert.equal(I.emailFor('malhar.0001@MA.com'),null);
});
test('random temporary passwords are typeable and not derived from PRN',()=>{
 for(let i=0;i<20;i++)assert.match(I.temporaryPassword('0001'),/^0001-\d{10}$/);
 assert.throws(()=>I.validateNewPassword('0001'));
 assert.throws(()=>I.validateNewPassword('123456789012345'));
 assert.throws(()=>I.validateNewPassword('aaaaaaaaaaaaaaaa'));
 assert.equal(I.validateNewPassword('PurpleKiteRiver'), 'PurpleKiteRiver');
});
test('student authorization requires exact account and existing student record',()=>{
 const a=I.studentAlias('Malhar',1,'MA');
 const m={uid:'student-uid',ownerUid:'owner-uid',studentId:'record1',role:'student',
  loginId:a.loginId,active:true};
 const idx={uid:m.uid,loginId:a.loginId,studentId:'record1',status:'ready',active:true};
 const learner={name:'Malhar'};
 assert.equal(I.profileForStudent(m.uid,a.email,m,idx,learner),true);
 assert.equal(I.profileForStudent(m.uid,a.email,m,idx,null),false);
 assert.equal(I.profileForStudent(m.uid,a.email,{...m,active:false},idx,learner),false);
 assert.equal(I.profileForStudent(m.uid,a.email,m,{...idx,studentId:'record2'},learner),false);
 assert.equal(I.profileForStudent('other',a.email,m,idx,learner),false);
 assert.equal(I.profileForStudent(m.uid,'owner@example.com',m,idx,learner),false);
});
