'use strict';
const D=require('./student_dashboard_logic'), A=require('./account_security');
const MODULES=['students','attendance','fees','marks'];
const MAX_RECORDS=5000, MAX_RECOVERY_WRITES=350, MAX_VERSIONS=5;
const roll=v=>{const s=String(v??'').trim();return /^\d+$/.test(s)&&Number(s)>0&&Number(s)<=2147483647?Number(s):null;};
const own=(r,uid)=>r.userId==null||r.userId===uid;
const historyKey=(m,r)=>m==='attendance'&&r.dateStr&&r.subject?
  JSON.stringify([r.dateStr,r.subject,r.class??'']):m==='marks'&&r.examName&&r.subject?
  JSON.stringify([r.examName,r.subject,r.class??'',r.date?.toMillis?.()??r.date??null]):null;
// Recovery is intentionally additive, only for a missing active student.
// Existing history always wins. Never merge two possibly overlapping fee ledgers.
function recoveryPlan({uid,sid,student,exists,classmates,saved,live,guard}){
  if(exists)throw Error('Student already exists. Recovery cannot overwrite existing data.');
  if(A.archived(student)||!own(student,uid)||typeof student.class!=='string'||!student.class.trim()||
     !roll(student.roll)||typeof student.name!=='string'||!student.name.trim()||
     (student.studentId!=null&&student.studentId!==sid))throw Error('Student backup is invalid or archived.');
  const number=roll(student.roll);
  if(classmates.some(r=>roll(r.roll)===number))throw Error('Roll number is already in use. Resolve it before recovery.');
  const records=[];let skipped=0;
  for(const m of MODULES.slice(1)){
    const current=live[m], existing=new Set(current.map(r=>r.id));
    const keys=new Set(current.map(r=>historyKey(m,r.data)).filter(Boolean));
    if(current.some(r=>!D.ownRecord(r.data,uid,sid)))throw Error('Live history has inconsistent ownership. Contact support.');
    for(const r of saved[m]){
      if(!D.ownRecord(r.data,uid,sid))throw Error('Backup history has inconsistent ownership.');
      const key=historyKey(m,r.data);
      if(existing.has(r.id)||(key&&keys.has(key))||(m==='fees'&&current.length)){skipped++;continue;}
      records.push({module:m,...r});
    }
  }
  if(records.length+2>MAX_RECOVERY_WRITES)throw Error('Student history exceeds the safe atomic recovery limit. Contact support.');
  const effectiveFees=live.fees.length?live.fees.map(r=>r.data):records.filter(r=>r.module==='fees').map(r=>r.data);
  const summary=D.fees(student,effectiveFees,uid,sid);
  const restored={...student,studentId:sid,pendingFees:summary.pending,
    feeRevision:D.amount(student.feeRevision)+1};
  const counters=Object.fromEntries(Object.entries(guard?.lastRollByClass??{}).filter(([,v])=>roll(v)).map(([k,v])=>[k,roll(v)]));
  counters[student.class]=Math.max(counters[student.class]??0,number,...classmates.map(r=>roll(r.roll)??0));
  return {student:restored,records,skipped,guard:{revision:D.amount(guard?.revision)+1,lastRollByClass:counters}};
}
module.exports={MODULES,MAX_RECORDS,MAX_RECOVERY_WRITES,MAX_VERSIONS,recoveryPlan};
