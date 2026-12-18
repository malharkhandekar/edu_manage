'use strict';
const {test}=require('node:test');
const assert=require('node:assert/strict');
const D=require('./student_dashboard_logic');
const S=require('./student_identity');
const owner='instituteA',sid='studentA';
const row=(x)=>({studentId:sid,userId:owner,...x});
const foreign=(x)=>({studentId:'studentB',userId:owner,...x});
test('new student access defaults deny and grants only known boolean flags',()=>{
 assert.deepEqual(D.permissions(null),{viewAttendance:false,viewMarks:false,viewFees:false,viewNotices:false,viewTimetable:false});
 const p={viewAttendance:true,viewMarks:true,viewFees:false,viewNotices:true};
 assert.deepEqual(D.validatePermissions(p),{...p,viewTimetable:false});
 assert.equal(D.validatePermissions({...p,viewTimetable:true}).viewTimetable,true);
 assert.throws(()=>D.validatePermissions({...p,viewRevenue:true}));
 assert.throws(()=>D.validatePermissions({...p,viewMarks:'true'}));
});
test('student fee course calculation matches owner ledger, never uses cached pendingFees',()=>{
 const student={fees:10000,pendingFees:99999,discount:500,phone:'secret'};
 const f=D.fees(student,[row({month:1,year:2026,paidAmount:3000,paymentIds:['secret']}),
   row({month:1,year:2026,paidAmount:500}),row({month:2,year:2026,paidAmount:'1000'}),
   foreign({paidAmount:50000}),row({userId:'other-owner',paidAmount:99999})],owner,sid);
 assert.deepEqual(f,{total:10000,paid:4500,pending:5500,discount:500,configured:true,
   payments:[{period:'2026-02',paidAmount:1000},{period:'2026-01',paidAmount:3500}]});
 assert.equal(D.fees({subjectFees:{Math:1000,English:2000},discount:100},[],owner,sid).total,2900);
 assert.equal(D.fees({fees:100},[row({paidAmount:200})],owner,sid).pending,0);
 assert.equal(D.fees({},[],owner,sid).configured,false);
});
test('attendance counts only own valid subject sessions in requested month',()=>{
 const a=D.attendance([
  row({dateStr:'2026-12-01',subject:'Math',status:'Present',phone:'private'}),
  row({dateStr:'2026-12-01',subject:'English',status:'Absent'}),
  row({dateStr:'2026-12-02',subject:'Math',status:'Leave'}),
  row({dateStr:'2026-11-30',subject:'Math',status:'Present'}),
  foreign({dateStr:'2026-12-01',status:'Present'}),row({dateStr:'2026-12-03',status:'fake'}),
 ],owner,sid,'2026-12');
 assert.equal(a.total,3);assert.equal(a.present,1);assert.equal(a.absent,1);assert.equal(a.leave,1);
 assert.equal(a.percentage,33.3);assert.equal(a.rows[0].phone,undefined);
 assert.equal(D.attendance([],owner,sid,'2026-12').percentage,null);
 assert.throws(()=>D.studentMonth('2026-13'));assert.throws(()=>D.studentMonth('bad'));
});
test('marks exclude foreign and invalid data and return only academic fields',()=>{
 const m=D.marks([
  row({marks:80,totalMarks:100,examName:'Unit A',subject:'Math',phone:'private'}),
  row({marks:45,totalMarks:50,examName:'Unit B',subject:'Math'}),
  foreign({marks:100,totalMarks:100}),row({marks:101,totalMarks:100}),
 ],owner,sid);
 assert.equal(m.count,2);assert.equal(m.average,85);assert.equal(m.rows[0].phone,undefined);
 assert.equal(D.marks([],owner,sid).average,null);
});
test('notice requests provide bounded text and no internal request metadata in inbox',()=>{
 const id='ABCDEFGHIJKLMNOPQRST';
 assert.deepEqual(D.validateNotice({requestId:id,kind:'notice',message:' Hello '}),
   {requestId:id,kind:'notice',message:'Hello'});
 assert.deepEqual(D.validateNotice({requestId:id,kind:'feeReminder',message:'Fake amount'}),
   {requestId:id,kind:'feeReminder',message:null});
 assert.throws(()=>D.validateNotice({requestId:id,kind:'notice',message:''}));
 assert.throws(()=>D.validateNotice({requestId:'x',kind:'notice',message:'Hi'}));
 const n=D.noticeProjection({title:'Hi',message:'Message',kind:'notice',inputMessage:'private',createdAt:new Date(1)});
 assert.deepEqual(n,{title:'Hi',message:'Message',kind:'notice',createdAt:1});
});
test('PRN prefix preserves an independently random private suffix',()=>{
 for(let i=0;i<20;i++)assert.match(S.temporaryPassword('0001'),/^0001-\d{10}$/);
 assert.throws(()=>S.temporaryPassword('x'));
});
