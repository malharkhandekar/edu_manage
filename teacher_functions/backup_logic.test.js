'use strict';
const {test}=require('node:test'),assert=require('node:assert/strict');
const B=require('./backup_logic'),D=require('./student_dashboard_logic');
const row=(id,data)=>({id,data:{studentId:'s1',userId:'ownerA',...data}});
const att=row('a1',{dateStr:'2026-12-03',subject:'Math',status:'Present',class:'Class 1'});
const payment=row('f1',{paidAmount:2000,month:12,year:2026});
const input=()=>({uid:'ownerA',sid:'s1',student:{studentId:'s1',name:'Dummy',class:'Class 1',roll:'2',fees:10000,pendingFees:1,feeRevision:4},exists:false,classmates:[{roll:3}],guard:{revision:9,lastRollByClass:{'Class 1':10,'Class 2':4}},saved:{attendance:[att],marks:[],fees:[payment]},live:{attendance:[],marks:[],fees:[]}});
test('recover missing student, history, real balance and monotonic roll guard',()=>{
 const p=B.recoveryPlan(input());
 assert.equal(p.student.pendingFees,8000);assert.equal(p.student.feeRevision,5);
 assert.deepEqual(p.records.map(r=>r.id),['a1','f1']);
 assert.deepEqual(p.guard,{revision:10,lastRollByClass:{'Class 1':10,'Class 2':4}});
});
test('existing student, duplicate roll, archived and foreign data are rejected',()=>{
 for(const patch of [{exists:true},{classmates:[{roll:'02'}]},{student:{...input().student,archived:true}},{student:{...input().student,userId:'other'}},{saved:{...input().saved,fees:[row('wrong',{studentId:'other'})]}}])
   assert.throws(()=>B.recoveryPlan({...input(),...patch}));
});
test('live attendance and fee ledger win; no overlapping payment is recreated',()=>{
 const x=input();x.live.attendance=[row('a1',{...att.data,status:'Absent'})];
 x.live.fees=[row('new',{paidAmount:5000})];
 const p=B.recoveryPlan(x);
 assert.equal(p.student.pendingFees,5000);assert.equal(p.records.length,0);assert.equal(p.skipped,2);
});
test('same live attendance with legacy ID is not duplicated',()=>{
 const x=input();x.live.attendance=[row('legacy',att.data)];
 const p=B.recoveryPlan(x);assert.deepEqual(p.records.map(r=>r.id),['f1']);
});
test('large recovery refused before any writes',()=>{
 const x=input();x.saved.attendance=Array.from({length:350},(_,i)=>row('a'+i,{dateStr:'2026-12-03',subject:'Math'}));
 assert.throws(()=>B.recoveryPlan(x),/atomic recovery limit/);
});
test('month range excludes prior or next month, validation retains padded dates',()=>{
 const r=D.monthBounds('2026-02');
 assert.deepEqual(r,{start:'2026-02-01',end:'2026-02-31'});
 assert.ok('2026-02-28'>=r.start&&'2026-02-28'<=r.end);
 assert.ok('2026-01-31'<r.start&&'2026-03-01'>r.end);
 assert.throws(()=>D.monthBounds('2026-2'));
});
