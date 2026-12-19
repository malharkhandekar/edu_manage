'use strict';
const C=require('./institute_catalog');
const A=require('./account_security');
const {createHash}=require('node:crypto');
const plans={
  free:{label:'Free',monthlyInr:0,importRows:25,promotion:false,finance:false},
  starter:{label:'Starter',monthlyInr:199,importRows:100,promotion:true,finance:false},
  pro:{label:'Pro',monthlyInr:499,importRows:100,promotion:true,finance:true},
  pilot:{label:'Testing access',monthlyInr:0,importRows:100,promotion:true,finance:true}
};
function planFor(d,now=Date.now(),pilot=false){
  if(pilot)return {id:'pilot',...plans.pilot};
  const id=d&&['starter','pro'].includes(d.plan)&&d.active===true&&
    Number.isSafeInteger(d.expiresAt)&&d.expiresAt>now?d.plan:'free';
  return {id,...plans[id]};
}
const safeId=x=>typeof x==='string'&&/^[A-Za-z0-9_-]{1,128}$/.test(x);
const requestId=x=>typeof x==='string'&&/^[A-Za-z0-9]{20}$/.test(x);
function name(v,max=100){
  if(typeof v!=='string'||!v.trim()||v.trim().length>max||/[\u0000-\u001f]/.test(v))throw Error('Enter a valid name.');
  return v.trim();
}
function phone(v){
  if(typeof v!=='string'||!/^\d{10}$/.test(v.trim()))throw Error('Enter a 10-digit phone number.');
  return v.trim();
}
function rupees(v,max=10000000){
  if(!Number.isSafeInteger(v)||v<0||v>max)throw Error('Enter a valid whole-rupee amount.');
  return v;
}
function day(v){
  if(typeof v!=='string'||!/^20\d\d-\d\d-\d\d$/.test(v))throw Error('Invalid date.');
  const n=new Date(v+'T00:00:00Z');
  if(!Number.isFinite(n.getTime())||n.toISOString().slice(0,10)!==v)throw Error('Invalid date.');
  return v;
}
function student(raw,cat){
  if(!raw||!cat.classes.includes(raw.class)||!C.validLabel(raw.class))throw Error('Choose an existing batch.');
  const rawFees=raw.subjectFees;
  if(!rawFees||typeof rawFees!=='object'||Array.isArray(rawFees))throw Error('Provide subject fees.');
  const pairs=Object.entries(rawFees);
  if(!pairs.length||pairs.length>40)throw Error('Select 1–40 subjects.');
  const subjectFees={};
  for(const [s,v] of pairs){
    if(!cat.subjects.includes(s)||!C.validLabel(s))throw Error('Unknown subject: '+s);
    subjectFees[s]=rupees(v);
    if(v===0)throw Error('Subject fees must be positive.');
  }
  const total=Object.values(subjectFees).reduce((a,b)=>a+b,0),discount=rupees(raw.discount??0);
  if(discount>total||total>10000000)throw Error('Invalid discount or total fee.');
  const result={name:name(raw.name),parent:name(raw.parent),phone:phone(raw.phone),
    class:raw.class,subjects:Object.keys(subjectFees),subjectFees,discount,fees:total-discount,pendingFees:total-discount};
  if(cat.academicYear)result.academicYear=cat.academicYear;
  return result;
}
function duplicateKey(row){
  const clean=v=>String(v??'').trim().toLowerCase().replace(/\s+/g,' ');
  const p=String(row.phone??row.parentPhone??'').replace(/\D/g,'').slice(-10);
  return JSON.stringify([clean(row.name),clean(row.class),p]);
}
function signatures(rows){return createHash('sha256').update(JSON.stringify(rows)).digest('hex');}
function countersFrom(guard,students){
  const m=new Map();
  for(const [k,v] of Object.entries(guard?.lastRollByClass??{})){
    if(Number.isSafeInteger(v)&&v>0&&v<=2147483647)m.set(k,v);
  }
  for(const d of students){
    const r=Number(d.roll);
    if(typeof d.class==='string'&&Number.isSafeInteger(r)&&r>0&&r<=2147483647)m.set(d.class,Math.max(m.get(d.class)??0,r));
  }
  return m;
}
function nextRoll(c,cls){
  const n=(c.get(cls)??0)+1;
  if(n>2147483647)throw Error('Roll number capacity reached.');
  c.set(cls,n);return n;
}
function buildImport(rows,existing,guard,cat,limit){
  if(!Array.isArray(rows)||!rows.length||rows.length>limit)throw Error('Choose 1–'+limit+' rows per import.');
  const known=new Set(existing.map(duplicateKey)),c=countersFrom(guard,existing);
  const counts=new Map();
  for(const d of existing)counts.set(d.class,(counts.get(d.class)??0)+1);
  const result=rows.map((raw,i)=>{
    const d=student(raw,cat), key=duplicateKey(d);
    if(known.has(key))throw Error('Row '+(i+1)+' matches an existing or repeated student. Review the preview.');
    known.add(key);
    const size=(counts.get(d.class)??0)+1;if(size>200)throw Error("The batch would exceed the 200-student pilot limit.");counts.set(d.class,size);
    return {...d,roll:nextRoll(c,d.class)};
  });
  return {rows:result,counters:Object.fromEntries(c)};
}
function buildPromote(ids,from,to,year,existing,guard,cat){
  if(!Array.isArray(ids)||!ids.length||ids.length>100||ids.some(x=>!safeId(x))||new Set(ids).size!==ids.length||
      !cat.classes.includes(from)||!cat.classes.includes(to)||from===to||!C.yearValid(year)||year!==cat.academicYear)
    throw Error('Choose unique students, different batches and the active academic year.');
  const byId=new Map(existing.map(d=>[d.id,d])),c=countersFrom(guard,existing);
  if(existing.filter(d=>d.class===to).length+ids.length>200)throw Error("Target batch would exceed the 200-student pilot limit.");
  const rows=ids.map(id=>{
    const d=byId.get(id);
    if(A.archived(d)||d.deleted===true||d.class!==from)throw Error('Student roster changed; reload before promotion.');
    return {id,from,previousRoll:d.roll??null,class:to,roll:nextRoll(c,to),academicYear:year};
  });
  return {rows,counters:Object.fromEntries(c)};
}
module.exports={plans,planFor,safeId,requestId,name,phone,rupees,day,student,duplicateKey,signatures,buildImport,buildPromote};
