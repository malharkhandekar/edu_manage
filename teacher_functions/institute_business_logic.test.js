'use strict';
const test=require('node:test'),assert=require('node:assert/strict');
const C=require('./institute_catalog'),L=require('./institute_business_logic');
const cat=C.catalog({classes:['JEE 2027'],subjects:['Physics','संस्कृत'],academicYear:'2026-2027'});
const raw={name:'Asha',parent:'Ravi',phone:'9876543210',class:'JEE 2027',subjectFees:{Physics:4000,'संस्कृत':1000},discount:300};
test('append-only catalog retains defaults; Unicode, case-insensitive uniqueness and reserved keys',()=>{
 assert.equal(cat.classes[0],'Class 1');assert.ok(cat.classes.includes('JEE 2027'));assert.ok(cat.subjects.includes('संस्कृत'));
 assert.equal(C.append(cat.subjects,['physics']).length,cat.subjects.length);
 for(const k of ['All','A_B','A/B',' A','A  B'])assert.throws(()=>C.append(cat.subjects,[k]));
 assert.equal(C.yearValid('2026-2028'),false);
});
test('imports allocate sequential rolls and compute course fee after discount',()=>{
 const r=L.buildImport([raw,{...raw,name:'Bina'}],[{name:'Old',class:raw.class,roll:5}],{lastRollByClass:{[raw.class]:8}},cat,25);
 assert.deepEqual(r.rows.map(x=>x.roll),[9,10]);assert.equal(r.rows[0].fees,4700);assert.equal(r.rows[0].pendingFees,4700);
 assert.equal(r.rows[0].academicYear,'2026-2027');
});
test('duplicates, invalid phone, unknown subjects and excess discounts rejected',()=>{
 assert.throws(()=>L.buildImport([raw,{...raw,name:' asha '}],[],{},cat,25),/duplicate|matches/);
 for(const v of [{phone:'123'},{subjectFees:{Unknown:1}},{discount:6000},{subjectFees:{Physics:-1}}])assert.throws(()=>L.student({...raw,...v},cat));
 assert.throws(()=>L.buildImport([raw,raw],[],{},cat,1),/1–1/);
});
test('promotion preserves IDs, uses target roll guard and rejects stale/archived students',()=>{
 const students=[{id:'student1',class:'Class 1',roll:4},{id:'student2',class:'JEE 2027',roll:7}];
 const out=L.buildPromote(['student1'],'Class 1','JEE 2027','2026-2027',students,{},cat);
 assert.deepEqual(out.rows,[{id:'student1',from:'Class 1',previousRoll:4,class:'JEE 2027',roll:8,academicYear:'2026-2027'}]);
 assert.throws(()=>L.buildPromote(['student1'],'Class 2','JEE 2027','2026-2027',students,{},cat));
 assert.throws(()=>L.buildPromote(['student1'],'Class 1','JEE 2027','2026-2027',[{...students[0],isArchived:true}],{},cat));
});
test('plans are server-selected, expire, and cannot be activated by request payload',()=>{
 assert.equal(L.planFor({plan:'pro',active:true,expiresAt:1000},1001).id,'free');
 assert.equal(L.planFor({plan:'pro',active:false,expiresAt:9999},1000).id,'free');
 assert.equal(L.planFor({plan:'pro',active:true,expiresAt:9999},1000).finance,true);
 assert.equal(L.planFor({},1000,true).id,'pilot');
});
test('custom batch works with assignment, timetable and marks scope',()=>{
 const V=require('./validation'),P=require('./portal_policy'),D=require('./erp_day5_logic');
 const v=V.validateCreate({name:'Teacher',classes:['JEE 2027'],subjects:['Physics'],requestId:'abcdefghijklmnopqrst'},cat);
 assert.deepEqual(v.classes,['JEE 2027']);
 assert.equal(P.learnerScope({mode:'marks',className:'JEE 2027',subject:'Physics',examName:'[2026-2027] Exam'},cat).subject,'Physics');
 assert.equal(D.slot({id:'x',version:null,className:'JEE 2027',subject:'Physics',day:'Monday',start:'10:00',end:'11:00',teacherUid:null},cat).className,'JEE 2027');
});
test('all feature endpoints require owner authorization before DB access',async()=>{
 class H extends Error{constructor(code,msg){super(msg);this.code=code;}}
 const api=require('./institute_business')({onCall:(_,f)=>f,HttpsError:H,opts:{},
   db:new Proxy({}, {get(){throw Error('DB access before authorization');}}),
   requireOwner:async()=>{throw new H('permission-denied','owner required');},failValidation:f=>f()});
 for(const [name,fn] of Object.entries(api))await assert.rejects(fn({data:{ownerUid:'other'}}),{code:'permission-denied'},name);
});
