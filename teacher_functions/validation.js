'use strict';
const crypto = require('node:crypto');
const CLASSES = Array.from({length:10}, (_,i)=>`Class ${i+1}`);
const SUBJECTS = ['English','Math','Science','Computer','Sanskrit'];
const DOMAIN = 'login.edumanage.invalid';
const MAX_ACCOUNTS = 20; // Pilot safety limit; real subscription limits are a later task.
const normalizeArray = (a,allowed) => {
  if (!Array.isArray(a) || !a.length || a.length > allowed.length ||
      a.some(v=>typeof v!=='string' || !allowed.includes(v))) {
    throw new Error('Select valid classes and subjects.');
  }
  return [...new Set(a)].sort();
};
function validateCreate(data) {
  if (!data || typeof data.name !== 'string' || data.name.trim().length < 2 ||
      data.name.trim().length > 100 || typeof data.requestId !== 'string' ||
      !/^[a-zA-Z0-9]{20}$/.test(data.requestId)) {
    throw new Error('Enter a valid teacher name and request.');
  }
  return {name:data.name.trim(), classes:normalizeArray(data.classes,CLASSES),
    subjects:normalizeArray(data.subjects,SUBJECTS), requestId:data.requestId};
}
function makeCredentials() {
  const loginId='EDU-T-'+crypto.randomBytes(6).toString('hex').toUpperCase();
  return {loginId,email:loginId.toLowerCase()+'@'+DOMAIN};
}
function newPassword() { return crypto.randomBytes(18).toString('base64url'); }
function isManaged(email) {return typeof email==='string' && email.toLowerCase().endsWith('@'+DOMAIN);}
function validateTeacherUid(uid) {
  if(typeof uid!=='string' || !/^[a-zA-Z0-9]{20}$/.test(uid)) throw new Error('Invalid teacher account.');
  return uid;
}
module.exports={CLASSES,SUBJECTS,DOMAIN,MAX_ACCOUNTS,validateCreate,makeCredentials,newPassword,isManaged,validateTeacherUid};
