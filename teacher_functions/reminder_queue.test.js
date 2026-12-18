'use strict';
const {test}=require('node:test'), assert=require('node:assert/strict');
const Q=require('./reminder_queue'),P=require('./erp_day5_logic');
const now=Date.parse('2026-12-18T03:30:00Z');
const fresh=()=>({enabled:true,nextRun:now});
test('due-only claim; lease blocks another scheduler; expired retry preserves cursor',()=>{
 const j=Q.claim(fresh(),now,'a');
 assert.equal(j.queueWeek,P.weekKey(now));
 assert.equal(Q.claim({...fresh(),...j},now+1000,'b'),null);
 const p={...fresh(),...j,queueCursor:'stu_20',queueSent:4};
 const retry=Q.claim(p,now+Q.LEASE_MS,'b');
 assert.equal(retry.queueCursor,'stu_20');assert.equal(retry.queueSent,4);
 assert.equal(retry.queueToken,'b');
});
test('partial page saves cursor and counts, final page schedules next Monday',()=>{
 const j=Q.claim(fresh(),now,'a'),p={...fresh(),...j};
 const first=Q.finish(p,j,{sent:15,skipped:85,cursor:'s100',more:true,now:now+100});
 assert.equal(first.queueCursor,'s100');assert.equal(first.queueSent,15);
 const next=Q.claim({...p,...first},first.nextRun,'b');
 const last=Q.finish({...p,...first,...next},next,{sent:8,skipped:12,cursor:'s120',more:false,now:first.nextRun+100});
 assert.equal(last.lastSent,23);assert.equal(last.lastSkipped,97);
 assert.equal(last.nextRun,P.nextMonday(now));
 assert.equal(last.queueCursor,null);
});
test('disable/re-enable and new week invalidate old job and cursor',()=>{
 const j=Q.claim(fresh(),now,'a'),p={...fresh(),...j};
 const disabled={...p,...Q.enable(p,false,now+1000)};
 assert.equal(Q.current(disabled,j),false);
 const reopened={...disabled,...Q.enable(disabled,true,now+2000)};
 assert.equal(Q.finish(reopened,j,{sent:1,skipped:0,more:false,now:now+3000}),null);
 const newWeek=Q.claim({...p,queueCursor:'s100',queueSent:25},now+7*86400000,'b');
 assert.equal(newWeek.queueCursor,null);assert.equal(newWeek.queueSent,0);
 assert.equal(Q.finish(p,j,{sent:1,skipped:0,more:false,now:now+7*86400000}),null);
});
test('bounded concurrency and partial failure do not advance page',async()=>{
 let active=0,peak=0;
 const r=await Q.work(Array.from({length:25},(_,i)=>i),async i=>{
  active++;peak=Math.max(active,peak);await new Promise(r=>setTimeout(r,1));active--;
  return i%2===0?'sent':'duplicate';
 });
 assert.ok(peak<=Q.WORKERS);assert.deepEqual(r,{sent:13,skipped:12});
 await assert.rejects(Q.work([1,2],async i=>{if(i===1)throw Error();return 'sent';}));
 await assert.rejects(Q.work([1],async()=> 'disabled'));
});
