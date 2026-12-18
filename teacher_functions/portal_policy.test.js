'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const P=require('./portal_policy');
const loginId='EDU-T-ABCDEF123456', uid='teacher123', email=loginId.toLowerCase()+'@login.edumanage.invalid';
const scope={mode:'marks',className:'Class 1',subject:'Math',examName:'Unit 1'};
const membership={uid,loginId,ownerUid:'owner123',role:'teacher',active:true,mustChangePassword:false,
 classes:['Class 1'],subjects:['Math'],permissions:{viewStudents:true,manageAttendance:true,manageMarks:true}};
test('only owner-selected academic flags can be granted; finance stays forbidden',()=>{
 const valid={classes:['Class 1'],subjects:['Math'],permissions:{viewStudents:true,manageAttendance:false,manageMarks:true}};
 const p=P.validateSettings(valid).permissions;
 assert.equal(p.manageMarks,true);
 for(const k of ['viewFees','collectFees','viewRevenue','manageTimetable','sendNotifications'])assert.equal(p[k],false);
 assert.equal(P.validateSettings({...valid,permissions:{...valid.permissions,manageTimetable:true,sendNotifications:true}}).permissions.sendNotifications,true);
 assert.throws(()=>P.validateSettings({...valid,permissions:{...valid.permissions,viewFees:true}}));
 assert.throws(()=>P.validateSettings({...valid,classes:['Other Class']}));
 assert.throws(()=>P.validateSettings({...valid,permissions:{...valid.permissions,manageMarks:'true'}}));
});
test('authorization enforces authenticated identity and every boundary',()=>{
 assert.equal(P.authorized(membership,uid,email,scope),true);
 for(const m of [null,{...membership,mustChangePassword:true},{...membership,credentialChanging:true},{...membership,active:false},{...membership,uid:'other'},
   {...membership,role:'student'},{...membership,ownerUid:uid},
   {...membership,permissions:{}},{...membership,classes:['Class 2']},
   {...membership,subjects:['Science']}]) {
   assert.equal(P.authorized(m,uid,email,scope),false);
 }
 assert.equal(P.authorized(membership,'different',email,scope),false);
 assert.equal(P.authorized(membership,uid,'owner@example.com',scope),false);
 assert.equal(P.authorized(membership,uid,email,{...scope,mode:'fees'}),false);
});
test('roster projection never exposes fees, contacts or private fields',()=>{
 const student={name:'Dummy',roll:7,class:'Class 1',subjects:['Math'],fees:10000,phone:'123',parent:'Private'};
 assert.deepEqual(P.learnerRow('sid',student),{id:'sid',name:'Dummy',roll:'7'});
 assert.equal(P.eligible(student,scope),true);
 assert.equal(P.eligible(student,{...scope,subject:'Science'}),false);
 assert.equal(P.eligible(student,{...scope,className:'Class 2'}),false);
});
test('scope rejects unsupported modules, invalid dates and unsafe exam names',()=>{
 assert.deepEqual(P.learnerScope(scope),scope);
 for(const bad of [{...scope,mode:'fees'},{...scope,className:'Class 11'},
   {...scope,examName:'bad/path'},{...scope,examName:''},{...scope,subject:'All'},
   {...scope,mode:'attendance',date:'2026-02-30'}]) assert.throws(()=>P.learnerScope(bad));
 assert.equal(P.learnerScope({...scope,mode:'attendance',date:'2026-12-18'}).date,'2026-12-18');
});
test('record IDs match existing owner schema and reject collisions',()=>{
 assert.equal(P.recordId('owner123','student1',scope),'owner123_student1_Class_1_Math_Unit_1');
 const att={mode:'attendance',className:'Class 1',subject:'Math',date:'2026-12-18'};
 assert.equal(P.recordId('owner123','student1',att),'owner123_student1_2026-12-18_Math');
 const existing={userId:'owner123',studentId:'student1',class:'Class 1',subject:'Math',examName:'Unit 1'};
 assert.ok(P.matchingRecord(existing,'owner123','student1',scope));
 assert.equal(P.matchingRecord({...existing,examName:'Unit_1'},'owner123','student1',scope),false);
});
test('edits require safe IDs, explicit version, valid attendance and marks',()=>{
 const e={id:'student1',version:null,marks:8,totalMarks:10};
 assert.deepEqual(P.validateEdits({edits:[e]},scope),[e]);
 for(const edits of [[{...e,marks:11}],[{...e,marks:-1}],[{...e,totalMarks:0}],
  [{...e,id:'a/b'}],[{...e,version:undefined}],[e,e],[]])
   assert.throws(()=>P.validateEdits({edits},scope));
 const a={id:'student1',version:'123:456',status:'Present'};
 assert.deepEqual(P.validateEdits({edits:[a]},{mode:'attendance'}),[a]);
 assert.throws(()=>P.validateEdits({edits:[{...a,status:'Fake'}]},{mode:'attendance'}));
});
