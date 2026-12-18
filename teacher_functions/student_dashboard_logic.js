'use strict';
const REQUIRED_FLAGS=['viewAttendance','viewMarks','viewFees','viewNotices'];
const FLAGS=[...REQUIRED_FLAGS,'viewTimetable'];
const LIMITS={attendance:500,marks:500,fees:240,notices:50};
function permissions(raw){
  return Object.fromEntries(FLAGS.map(k=>[k,raw?.[k]===true]));
}
function validatePermissions(raw){
  if(!raw||typeof raw!=='object'||Array.isArray(raw)||REQUIRED_FLAGS.some(k=>typeof raw[k]!=='boolean')||
    Object.keys(raw).some(k=>!FLAGS.includes(k)||typeof raw[k]!=='boolean'))
    throw new Error('Invalid student access settings.');
  return permissions(raw);
}
function studentMonth(value){
  if(typeof value!=='string'||!/^20\d\d-(0[1-9]|1[0-2])$/.test(value))
    throw new Error('Choose a valid attendance month.');
  return value;
}
function monthBounds(value){
  const period=studentMonth(value);
  // dateStr is canonical yyyy-MM-dd; lexicographic bounds include all days.
  return {start:period+'-01',end:period+'-31'};
}
function ownRecord(row,owner,sid){
  return !!row&&row.studentId===sid&&(row.userId===undefined||row.userId===null||row.userId===owner);
}
function amount(v){
  if(typeof v==='number'&&Number.isFinite(v))return Math.max(0,Math.trunc(v));
  if(typeof v==='string'&&/^[+-]?\d+$/.test(v.trim())){
    const n=Number(v.trim());return Number.isSafeInteger(n)?Math.max(0,n):0;
  }
  return 0;
}
function fees(learner,rows,owner,sid){
  const sf=learner.subjectFees;
  const gross=sf&&typeof sf==='object'&&!Array.isArray(sf)?
    Object.values(sf).reduce((a,v)=>a+amount(v),0):0;
  const total=learner.fees==null?Math.max(0,gross-amount(learner.discount)):amount(learner.fees);
  const own=rows.filter(r=>ownRecord(r,owner,sid));
  const paid=own.reduce((sum,r)=>sum+amount(r.paidAmount),0);
  const periods=new Map();
  for(const r of own){
    const month=amount(r.month),year=amount(r.year),paidAmount=amount(r.paidAmount);
    if(!paidAmount)continue;
    const key=month>=1&&month<=12&&year>=1900&&year<=9999?
      year+'-'+String(month).padStart(2,'0'):'other';
    periods.set(key,(periods.get(key)||0)+paidAmount);
  }
  return {total,paid,pending:Math.max(0,total-paid),discount:amount(learner.discount),
    configured:learner.fees!=null||gross>0||paid>0,
    payments:[...periods.entries()].sort(([a],[b])=>b.localeCompare(a)).map(([period,paidAmount])=>({period,paidAmount}))};
}
function attendance(rows,owner,sid,period){
  const statuses=['Present','Absent','Leave'];
  const own=rows.filter(r=>ownRecord(r,owner,sid)&&typeof r.dateStr==='string'&&
    /^20\d\d-\d\d-\d\d$/.test(r.dateStr)&&r.dateStr.startsWith(period+'-')&&statuses.includes(r.status));
  const clean=own.map(r=>({date:r.dateStr,subject:String(r.subject??'General').slice(0,100),
    status:r.status,className:String(r.class??'').slice(0,50)}))
    .sort((a,b)=>b.date.localeCompare(a.date)||a.subject.localeCompare(b.subject));
  const present=clean.filter(r=>r.status==='Present').length,absent=clean.filter(r=>r.status==='Absent').length,leave=clean.filter(r=>r.status==='Leave').length;
  const total=clean.length;
  return {period,total,present,absent,leave,percentage:total?Math.round(present/total*1000)/10:null,rows:clean};
}
function dateMs(value){
  try{
    if(value&&typeof value.toMillis==='function')return value.toMillis();
    if(value instanceof Date)return value.getTime();
    if(typeof value==='string'){const d=Date.parse(value);return Number.isFinite(d)?d:null;}
  }catch(_){}
  return null;
}
function marks(rows,owner,sid){
  const clean=rows.filter(r=>ownRecord(r,owner,sid)&&Number.isInteger(r.marks)&&Number.isInteger(r.totalMarks)&&r.totalMarks>0&&r.marks>=0&&r.marks<=r.totalMarks)
    .map(r=>({examName:String(r.examName??'Exam').slice(0,100),subject:String(r.subject??'').slice(0,100),
      className:String(r.class??'').slice(0,50),marks:r.marks,totalMarks:r.totalMarks,
      dateMs:dateMs(r.date),percentage:Math.round(r.marks/r.totalMarks*1000)/10}))
    .sort((a,b)=>(b.dateMs??0)-(a.dateMs??0)||a.examName.localeCompare(b.examName));
  return {count:clean.length,average:clean.length?Math.round(clean.reduce((a,r)=>a+r.marks/r.totalMarks*100,0)/clean.length*10)/10:null,rows:clean};
}
function validateNotice(data){
  if(!data||typeof data.requestId!=='string'||!/^[a-zA-Z0-9]{20}$/.test(data.requestId))
    throw new Error('Invalid message request.');
  if(data.kind==='feeReminder')return {requestId:data.requestId,kind:'feeReminder',message:null};
  if(data.kind!=='notice'||typeof data.message!=='string'||!data.message.trim()||data.message.trim().length>500)
    throw new Error('Enter a message of 1–500 characters.');
  return {requestId:data.requestId,kind:'notice',message:data.message.trim()};
}
function noticeProjection(row){
  return {title:String(row.title??'Message').slice(0,100),message:String(row.message??'').slice(0,500),
    kind:row.kind==='feeReminder'?'feeReminder':'notice',createdAt:dateMs(row.createdAt),
    ...(typeof row.senderName==='string'?{senderName:row.senderName.slice(0,100)}:{})};
}
module.exports={FLAGS,LIMITS,permissions,validatePermissions,studentMonth,monthBounds,ownRecord,amount,fees,attendance,marks,validateNotice,noticeProjection};
