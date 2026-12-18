'use strict';
const crypto=require('node:crypto');
const DOMAIN='login.edumanage.invalid';
const TEMP_MS=24*60*60*1000;
const MAX_PRN=500; // Isolated pilot quota, NOT a subscription plan.
const ALIAS=/^([a-z][a-z0-9]{0,19})\.([0-9]{4,6})@([A-Z][A-Z0-9]{1,11})$/;
function latinWords(value){
  return String(value??'').normalize('NFKD').replace(/[\u0300-\u036f]/g,'').match(/[A-Za-z][A-Za-z0-9]*/g)||[];
}
function instituteBase(name){
  const words=latinWords(name);
  if(!words.length)return 'EI';
  const base=words.length===1?words[0].slice(0,6):words.map(w=>w[0]).join('').slice(0,6);
  return (base.length>=2?base:base+'I').toUpperCase()||'EI';
}
function studentAlias(name, number, code){
  if(!Number.isSafeInteger(number)||number<1||number>999999||!/^[A-Z][A-Z0-9]{1,11}$/.test(code))
    throw new Error('Invalid PRN or institute code.');
  const given=(latinWords(name)[0]||'student').toLowerCase().slice(0,20);
  const prn=String(number).padStart(4,'0');
  const loginId=given+'.'+prn+'@'+code;
  return {loginId,prn,email:emailFor(loginId)};
}
function emailFor(loginId){
  const m=ALIAS.exec(loginId);
  return m?'s.'+m[1]+'.'+m[2]+'.'+m[3].toLowerCase()+'@'+DOMAIN:null;
}
function validStudentId(id){
  return typeof id==='string'&&id.length>0&&id.length<=150&&
    !id.includes('/')&&id!=='.'&&id!=='..'&&!/^__.*__$/.test(id);
}
function temporaryPassword(prn){
  if(typeof prn!=='string'||!/^\d{4,6}$/.test(prn))throw new Error('Invalid PRN.');
  // PRN is a public prefix only. The private suffix is independently random.
  return prn+'-'+String(crypto.randomInt(0,10000000000)).padStart(10,'0');
}
function validateNewPassword(password){
  if(typeof password!=='string'||password.length<15||password.length>64||
    !/[A-Za-z\p{L}]/u.test(password)||password.trim()!==password||
    /^(.)\1+$/.test(password))throw new Error('Choose a password of 15–64 characters containing letters. Use three unrelated words.');
  return password;
}
function profileForStudent(uid, email, member, index, learner){
  return !!member&&!!index&&!!learner&&learner.archived!==true&&learner.isArchived!==true&&learner.status!=='archived'&&member.archived!==true&&index.archived!==true&&member.credentialChanging!==true&&index.credentialChanging!==true&&member.uid===uid&&member.role==='student'&&
    member.active===true&&validStudentId(member.ownerUid)&&member.ownerUid!==uid&&
    validStudentId(member.studentId)&&emailFor(member.loginId)===email&&
    index.uid===uid&&index.loginId===member.loginId&&index.studentId===member.studentId&&
    index.status==='ready'&&index.active===true;
}
module.exports={TEMP_MS,MAX_PRN,instituteBase,studentAlias,emailFor,validStudentId,
  temporaryPassword,validateNewPassword,profileForStudent};
