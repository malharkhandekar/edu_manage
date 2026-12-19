'use strict';
const { Timestamp } = require('firebase-admin/firestore');
const P = require('./portal_policy');
const A = require('./account_security');
const C=require('./institute_catalog');

// Register against the same Admin SDK app and authorization helpers as Task 2.
// All teacher academic data travels through these callable functions, not
// through direct client reads of private student or fee documents.
module.exports = function register({onCall, HttpsError, opts, db, auth, withTeacherLock, failValidation}) {
  const error = (code, message) => new HttpsError(code,message);
  const deny = () => error('permission-denied','That class, subject or module is not assigned to you.');
  const version = snap => snap.exists ? snap.updateTime.seconds + ':' + snap.updateTime.nanoseconds : null;
  const membershipRef = uid => db.collection('portal_access').doc(uid);
  const collection = (owner,name) => db.collection('users').doc(owner).collection(name);
  const recordRef = (owner,sid,s) => collection(owner,s.mode).doc(P.recordId(owner,sid,s));
  const checkRecord = (snap,owner,sid,s) => {
    if (snap.exists && !P.matchingRecord(snap.data(),owner,sid,s)) {
      throw error('failed-precondition','A conflicting existing record needs owner review.');
    }
  };
  async function identity(request) {
    if (!request.auth) throw error('unauthenticated','Sign in again.');
    const id = request.auth.uid;
    let user;
    try {user = await auth.getUser(id);} catch (_) {throw deny();}
    const email = request.auth.token.email;
    if (user.disabled || !email || user.email !== email) throw deny();
    const validAfter = Date.parse(user.tokensValidAfterTime || '');
    if (Number.isFinite(validAfter) &&
        Number(request.auth.token.auth_time || 0) * 1000 < validAfter)
      throw error('unauthenticated','Session expired. Sign in again.');
    return { id, email, token:request.auth.token, user };
  }
  async function authorize(tx, who, scope) {
    const membership = (await tx.get(membershipRef(who.id))).data();
    if (!A.freshSession(who.token,who.user,membership)||!P.authorized(membership, who.id, who.email, scope)) throw deny();
    return membership.ownerUid;
  }
  const eduSetTeacherPermissions = onCall(opts, async request => {
    return withTeacherLock(request, async t => {
      const catalog=await C.load(db,t.ownerUid);
      const settings=failValidation(()=>P.validateSettings(request.data,catalog));
      // Owner and membership copies change together, with all financial access denied.
      const batch = db.batch();
      batch.update(t.membershipRef, settings);
      batch.update(t.teacherRef, settings);
      await batch.commit();
      return { saved: true };
    });
  });
  const eduTeacherLoad = onCall(opts, async request => {
    const s = failValidation(() => P.learnerScope(request.data,null));
    const who = await identity(request);
    return db.runTransaction(async tx => {
      const owner = await authorize(tx, who, s);
      const students = await tx.get(collection(owner,'students').where('class','==',s.className).limit(P.MAX_CLASS+1));
      if (students.size > P.MAX_CLASS) throw error('resource-exhausted','Class exceeds the 200-student pilot limit.');
      const selected = students.docs.filter(d=>P.eligible(d.data(),s));
      const rows = selected.map(d=>P.learnerRow(d.id,d.data()));
      if (s.mode !== 'roster' && selected.length) {
        const docs = await tx.getAll(...selected.map(d=>recordRef(owner,d.id,s)));
        for (let i=0;i<docs.length;i++) {
          const snap=docs[i], row=rows[i];
          checkRecord(snap, owner, row.id, s);
          const d=snap.data();
          row.version=version(snap);
          if (s.mode==='attendance') row.status=P.STATUS.includes(d?.status)?d.status:null;
          else {
            row.marks=Number.isInteger(d?.marks)?d.marks:null;
            row.totalMarks=Number.isInteger(d?.totalMarks)?d.totalMarks:null;
          }
        }
      }
      return { rows };
    });
  });
  const eduTeacherSave = onCall(opts, async request => {
    const s = failValidation(()=>P.learnerScope(request.data,null));
    const edits = failValidation(()=>P.validateEdits(request.data,s));
    const who=await identity(request);
    return db.runTransaction(async tx=>{
      const owner=await authorize(tx,who,s);
      if(s.mode==='marks'){
        const catalog=C.catalog((await tx.get(C.ref(db,owner))).data());
        if(catalog.academicYear&&!s.examName.startsWith('['+catalog.academicYear+'] '))
          throw error('failed-precondition','Academic year changed. Reopen the teacher portal before saving marks.');
      }
      const students=await tx.getAll(...edits.map(e=>collection(owner,'students').doc(e.id)));
      const records=await tx.getAll(...edits.map(e=>recordRef(owner,e.id,s)));
      // Validate the current membership, current enrollment, record identity and
      // the last-seen version INSIDE the transaction before making any writes.
      for(let i=0;i<edits.length;i++){
        if(!P.eligible(students[i].data(),s))throw deny();
        checkRecord(records[i],owner,edits[i].id,s);
        if(version(records[i])!==edits[i].version)
          throw error('aborted','A record changed after loading. Reload and review before saving.');
      }
      for(let i=0;i<edits.length;i++){
        const e=edits[i], student=students[i].data();
        const row={studentId:e.id,studentName:student.name??'',studentRoll:student.roll??'',
          class:s.className,subject:s.subject,userId:owner};
        if(s.mode==='attendance'){
          Object.assign(row,{parentPhone:student.phone??'',status:e.status,
            dateStr:s.date,date:Timestamp.fromDate(new Date(s.date+'T12:00:00+05:30')),
            attendancePercentage:0});
        }else{
          Object.assign(row,{phone:student.phone??student.parentPhone??'',examName:s.examName,
            marks:e.marks,totalMarks:e.totalMarks,percentage:Math.round(e.marks/e.totalMarks*100),
            date:Timestamp.now()});
        }
        tx.set(records[i].ref,row,{merge:true});
      }
      return {saved:edits.length};
    });
  });
  return {eduSetTeacherPermissions,eduTeacherLoad,eduTeacherSave};
};
