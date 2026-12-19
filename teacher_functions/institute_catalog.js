'use strict';
// Stable display names are also legacy academic keys. Only append names;
// never silently rename or delete a key that existing records might reference.
const CLASSES=Array.from({length:10},(_,i)=>`Class ${i+1}`);
const SUBJECTS=['English','Math','Science','Computer','Sanskrit'];
function validLabel(v){
  return typeof v==='string' && v.length>=1 && v.length<=48 && v===v.trim() &&
    !/ {2,}/.test(v) && /^[\p{L}\p{M}\p{N}][\p{L}\p{M}\p{N} -]*$/u.test(v) &&
    v.toLowerCase()!=='all';
}
const same=(a,b)=>a.toLowerCase()===b.toLowerCase();
function list(defaults,extra){
  const rows=[...defaults];
  if(Array.isArray(extra))for(const v of extra.slice(0,100)){
    if(validLabel(v)&&!rows.some(x=>same(x,v))&&rows.length<80)rows.push(v);
  }
  return rows;
}
function yearValid(v){
  return typeof v==='string'&&/^20\d\d-20\d\d$/.test(v)&&+v.slice(5)===+v.slice(0,4)+1;
}
function catalog(data={}) {
  return {classes:list(CLASSES,data.classes),subjects:list(SUBJECTS,data.subjects),
    academicYear:yearValid(data.academicYear)?data.academicYear:null,
    logo:typeof data.logo==='string'&&data.logo.length<=110000?data.logo:null};
}
const ref=(db,uid)=>db.collection('users').doc(uid).collection('profile').doc('institute_catalog');
async function load(db,uid){return catalog((await ref(db,uid).get()).data());}
async function branding(db,uid){
  const root=db.collection('users').doc(uid);
  const [signup,profile,cat]=await Promise.all([root.get(),root.collection('profile').doc(uid).get(),load(db,uid)]);
  const valid=v=>typeof v==='string'?v.trim().slice(0,100):'';
  return {name:valid(profile.data()?.coachingName)||valid(signup.data()?.coachingName)||'EduManage',logo:cat.logo,academicYear:cat.academicYear};
}
function allowedLabel(label,allowed){return validLabel(label)&&(allowed==null||allowed.includes(label));}
function append(old,input){
  if(!Array.isArray(input)||input.length>80||input.some(v=>!validLabel(v)))throw Error('Use 1–48 letters, numbers, spaces or hyphens; All is reserved.');
  const next=[...old];
  for(const v of input){
    if(!next.some(x=>same(x,v)))next.push(v);
  }
  if(next.length>80)throw Error('Catalog limit is 80 entries.');
  return next;
}
function logoValue(v){
  if(v===null)return null;
  if(typeof v!=='string'||v.length>110000||!/^[A-Za-z0-9+/]+={0,2}$/.test(v))throw Error('Choose a PNG or JPEG under 80 KB.');
  const b=Buffer.from(v,'base64');
  if(b.length>80000||b.length<12||b.toString('base64')!==v||
    !(b.subarray(0,8).equals(Buffer.from([137,80,78,71,13,10,26,10]))||
      (b[0]===255&&b[1]===216&&b[2]===255)))throw Error('Choose a valid PNG or JPEG under 80 KB.');
  return v;
}
module.exports={CLASSES,SUBJECTS,validLabel,allowedLabel,yearValid,catalog,ref,load,branding,append,logoValue};
