'use strict';
const S=require('./student_identity');
// Firebase auth_time is in whole seconds. A credential transition invalidates
// sessions issued in the same second too; new login may need a short wait.
const second=()=>Math.floor(Date.now()/1000);
function freshSession(token, user, member={}){
  const time=Number(token?.auth_time);
  const after=Date.parse(user?.tokensValidAfterTime||'');
  return !!user&&!user.disabled&&typeof token?.email==='string'&&token.email===user.email&&
    Number.isSafeInteger(time)&&time>0&&
    (!Number.isFinite(after)||time*1000>=after)&&
    time>=(Number(member.sessionNotBefore)||0)&&member.credentialChanging!==true;
}
const newSessionBoundary=()=>second()+1;
const recent=token=>Number.isSafeInteger(Number(token?.auth_time))&&
  Date.now()-Number(token.auth_time)*1000<=5*60*1000&&Number(token.auth_time)<=second();
const archived=student=>!student||student.archived===true||student.isArchived===true||student.status==='archived';
const teacherReady=m=>!!m&&m.active===true&&m.mustChangePassword===false&&m.credentialChanging!==true;
const validatePassword=S.validateNewPassword;
module.exports={freshSession,newSessionBoundary,recent,archived,teacherReady,validatePassword};
