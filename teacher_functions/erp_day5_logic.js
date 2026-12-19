'use strict';
const A=require('./account_security');
const C=require('./institute_catalog');
const {CLASSES,SUBJECTS,DOMAIN}=require('./validation');
const DAYS=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
const MAX_SLOTS=500;
const fail=m=>{throw new Error(m);};
const id=v=>typeof v==='string'&&/^[A-Za-z0-9_-]{1,150}$/.test(v);
const text=(v,min,max)=>typeof v==='string'&&v.trim().length>=min&&v.trim().length<=max&&!/[\u0000-\u0008\u000b\u000c\u000e-\u001f]/.test(v)?v.trim():fail('Invalid text.');
const time=v=>typeof v==='string'&&/^([01]\d|2[0-3]):[0-5]\d$/.test(v);
function cls(v,allowed=CLASSES){if(!C.allowedLabel(v,allowed))fail('Choose a valid class.');return v;}
function slot(v,catalog={classes:CLASSES,subjects:SUBJECTS}){
  if(!v||!id(v.id)||!(v.version===null||Number.isSafeInteger(v.version)&&v.version>=1))fail('Invalid record version.');
  cls(v.className,catalog?.classes??null);
  if(!DAYS.includes(v.day)||!C.allowedLabel(v.subject,catalog?.subjects??null)||!time(v.start)||!time(v.end)||v.start>=v.end)
    fail('Choose a subject, weekday and valid start/end time.');
  if(v.teacherUid!==null&&!id(v.teacherUid))fail('Choose a valid teacher.');
  return {id:v.id,version:v.version,className:v.className,subject:v.subject,day:v.day,
    start:v.start,end:v.end,teacherUid:v.teacherUid,room:text(v.room??'',0,80)};
}
function overlaps(a,b){
  return a.day===b.day&&a.start<b.end&&b.start<a.end&&
    (a.className===b.className||(a.teacherUid!=null&&a.teacherUid===b.teacherUid));
}
function teacherScope(m,uid,email,flag,className){
  return A.teacherReady(m)&&m.uid===uid&&m.role==='teacher'&&id(m.ownerUid)&&m.ownerUid!==uid&&
    typeof m.loginId==='string'&&/^EDU-T-[A-Z0-9]{12}$/.test(m.loginId)&&
    email===m.loginId.toLowerCase()+'@'+DOMAIN&&m.permissions?.[flag]===true&&
    Array.isArray(m.classes)&&m.classes.includes(className);
}
function canEditSlot(actor,existing,next){
  if(actor.role==='owner')return true;
  return (!existing||(existing.teacherUid===actor.uid&&actor.classes.includes(existing.className)&&actor.subjects.includes(existing.subject)))&&
    (!next||(next.teacherUid===actor.uid&&actor.classes.includes(next.className)&&actor.subjects.includes(next.subject)));
}
function announcement(v,catalog={classes:CLASSES}){
  if(!v||!id(v.requestId))fail('Invalid message request ID.');
  const className=cls(v.className,catalog?.classes??null);
  if(v.studentId!==null&&!id(v.studentId))fail('Select a valid student.');
  return {requestId:v.requestId,className,studentId:v.studentId,title:text(v.title,1,100),message:text(v.message,1,500)};
}
function audience(className,sid){return sid?'student_'+sid:'class_'+cls(className,null).replace(' ','_');}
function slotProjection(idValue,d){
  return {id:idValue,version:d.version,className:d.className,subject:d.subject,
    day:d.day,start:d.start,end:d.end,teacherUid:d.teacherUid??null,teacherName:d.teacherName??'',room:d.room??''};
}
function sortedSlots(rows){return rows.sort((a,b)=>DAYS.indexOf(a.day)-DAYS.indexOf(b.day)||a.start.localeCompare(b.start));}
function weekKey(now=Date.now()){
  // Monday in Asia/Kolkata, independent of machine timezone.
  const date=new Date(now+330*60000);date.setUTCHours(0,0,0,0);
  date.setUTCDate(date.getUTCDate()-((date.getUTCDay()+6)%7));
  return date.toISOString().slice(0,10);
}
function nextMonday(now=Date.now()){
  // following Monday at 09:00 IST
  return Date.parse(weekKey(now)+'T03:30:00Z')+7*86400000;
}
module.exports={DAYS,MAX_SLOTS,id,text,cls,slot,overlaps,teacherScope,canEditSlot,announcement,audience,slotProjection,sortedSlots,weekKey,nextMonday};
