'use strict';
const {test}=require('node:test'),assert=require('node:assert/strict');
const P=require('./erp_day5_logic'),Q=require('./portal_policy'),D=require('./student_dashboard_logic');
const v={id:'slot1',version:null,className:'Class 1',subject:'Math',day:'Monday',start:'09:00',end:'10:00',teacherUid:'teacher1',room:'A'};
test('weekly timetable validates times and assignments',()=>{
  assert.deepEqual(P.slot(v),v);
  for(const bad of [{...v,end:'09:00'},{...v,start:'25:00'},{...v,day:'Funday'},{...v,className:'Class 99'},{...v,subject:'Other'},{...v,teacherUid:'a/b'},{...v,version:-1}])assert.throws(()=>P.slot(bad));
});
test('class and teacher clashes are rejected, adjacent and different days allowed',()=>{
  assert.ok(P.overlaps(v,{...v,subject:'English',teacherUid:'teacher2',start:'09:30',end:'10:30'}));
  assert.ok(P.overlaps(v,{...v,className:'Class 2'}));
  assert.ok(!P.overlaps(v,{...v,start:'10:00',end:'11:00'}));
  assert.ok(!P.overlaps(v,{...v,day:'Tuesday'}));
  assert.ok(!P.overlaps(v,{...v,className:'Class 2',teacherUid:'teacher2'}));
});
test('teacher may edit only own slots within assigned class and subject',()=>{
  const teacher={role:'teacher',uid:'teacher1',classes:['Class 1'],subjects:['Math']};
  assert.ok(P.canEditSlot(teacher,null,v));assert.ok(P.canEditSlot(teacher,v,null));
  assert.ok(!P.canEditSlot(teacher,{...v,teacherUid:'other'},v));
  assert.ok(!P.canEditSlot(teacher,null,{...v,subject:'English'}));
  assert.ok(!P.canEditSlot(teacher,null,{...v,className:'Class 2'}));
  assert.ok(P.canEditSlot({role:'owner'},v,{...v,teacherUid:null}));
});
test('new teacher grants default deny and enforce class scope and password gate',()=>{
  const u='teacher1',loginId='EDU-T-ABCDEF123456',email=loginId.toLowerCase()+'@login.edumanage.invalid';
  const m={uid:u,loginId,ownerUid:'owner1',role:'teacher',active:true,mustChangePassword:false,classes:['Class 1'],subjects:['Math'],permissions:{manageTimetable:true,sendNotifications:false}};
  assert.ok(P.teacherScope(m,u,email,'manageTimetable','Class 1'));
  assert.ok(!P.teacherScope(m,u,email,'sendNotifications','Class 1'));
  assert.ok(!P.teacherScope(m,u,email,'manageTimetable','Class 2'));
  assert.ok(!P.teacherScope({...m,mustChangePassword:true},u,email,'manageTimetable','Class 1'));
  assert.ok(!P.teacherScope(m,'other',email,'manageTimetable','Class 1'));
  const old=Q.validateSettings({classes:['Class 1'],subjects:['Math'],permissions:{viewStudents:true,manageAttendance:true,manageMarks:true}});
  assert.equal(old.permissions.manageTimetable,false);assert.equal(old.permissions.sendNotifications,false);
  assert.equal(D.permissions({viewNotices:true}).viewTimetable,false);
});
test('announcement recipients are separate scopes and messages are bounded',()=>{
  const input={requestId:'abc',className:'Class 1',studentId:null,title:'Test',message:'Hello class'};
  assert.deepEqual(P.announcement(input),input);
  assert.notEqual(P.audience('Class 1',null),P.audience('Class 2',null));
  assert.notEqual(P.audience('Class 1','1'),P.audience('Class 1',null));
  assert.throws(()=>P.announcement({...input,studentId:'a/b'}));
  assert.throws(()=>P.announcement({...input,message:'x'.repeat(501)}));
});
test('reminder weekly id is stable in India and rolls over Monday',()=>{
  assert.equal(P.weekKey(Date.parse('2026-12-13T18:29:59Z')),'2026-12-07');
  assert.equal(P.weekKey(Date.parse('2026-12-13T18:30:00Z')),'2026-12-14');
  assert.equal(P.nextMonday(Date.parse('2026-12-18T00:00:00Z')),Date.parse('2026-12-21T03:30:00Z'));
});
