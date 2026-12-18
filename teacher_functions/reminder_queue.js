'use strict';
const P=require('./erp_day5_logic');
// Process at most five institutes, one page of up to 100 accounts each.
// The retry lease is longer than the 540-second function timeout.
const PAGE_SIZE=100,INSTITUTES=5,LEASE_MS=20*60_000,WORKERS=4;
const count=v=>Number.isSafeInteger(v)&&v>=0?v:0;
function claim(p,now,token){
  if(!p||p.enabled!==true||!Number.isFinite(p.nextRun)||p.nextRun<=0||p.nextRun>now)return null;
  const week=P.weekKey(now),same=p.queueWeek===week;
  return {queueWeek:week,queueCursor:same&&P.id(p.queueCursor)?p.queueCursor:null,
    queueSent:same?count(p.queueSent):0,queueSkipped:same?count(p.queueSkipped):0,
    queueToken:token,nextRun:now+LEASE_MS};
}
function current(p,job){
  return p?.enabled===true&&p.queueToken===job.queueToken&&p.queueWeek===job.queueWeek;
}
function finish(p,job,{sent,skipped,cursor,more,now}){
  if(!current(p,job)||P.weekKey(now)!==job.queueWeek)return null;
  const totalSent=count(p.queueSent)+count(sent),totalSkipped=count(p.queueSkipped)+count(skipped);
  if(more)return {queueCursor:cursor,queueSent:totalSent,queueSkipped:totalSkipped,
    queueToken:null,nextRun:Math.max(p.nextRun,now+60_000)};
  return {queueCursor:null,queueSent:0,queueSkipped:0,queueToken:null,queueWeek:null,
    nextRun:P.nextMonday(now),lastRun:now,lastSent:totalSent,lastSkipped:totalSkipped};
}
function enable(p,enabled,now){
  if(enabled&&p?.enabled===true&&Number.isFinite(p.nextRun)&&p.nextRun>0)
    return {enabled:true,nextRun:p.nextRun};
  return {enabled,nextRun:enabled?now:null,queueToken:null,queueWeek:null,queueCursor:null,queueSent:0,queueSkipped:0};
}
// Wait for all independent transactions in a wave; if any fails, retry the
// same page after the lease. Notice IDs make already committed writes safe.
async function work(items,fn){
  let sent=0,skipped=0;
  for(let offset=0;offset<items.length;offset+=WORKERS){
    const wave=await Promise.allSettled(items.slice(offset,offset+WORKERS).map(fn));
    if(wave.some(r=>r.status==='rejected'))throw Error('Reminder page needs retry.');
    for(const r of wave){
      if(r.value==='sent')sent++;
      else if(['duplicate','skipped'].includes(r.value))skipped++;
      else throw Error('Reminder page no longer active.');
    }
  }
  return {sent,skipped};
}
module.exports={PAGE_SIZE,INSTITUTES,LEASE_MS,WORKERS,claim,current,finish,enable,work};
