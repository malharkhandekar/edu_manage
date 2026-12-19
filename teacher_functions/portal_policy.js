'use strict';
const A=require('./account_security');
const C=require('./institute_catalog');
const { CLASSES, SUBJECTS, DOMAIN } = require('./validation');
const REQUIRED_FLAGS = ['viewStudents', 'manageAttendance', 'manageMarks'];
const FLAGS = [...REQUIRED_FLAGS,'manageTimetable','sendNotifications'];
const MODES = { roster: 'viewStudents', attendance: 'manageAttendance', marks: 'manageMarks' };
const MAX_CLASS = 200;
const MAX_TOTAL = 100000;
const STATUS = ['Present', 'Absent', 'Leave'];
const validId = s => typeof s === 'string' && s.length > 0 && s.length <= 150 &&
  !s.includes('/') && s !== '.' && s !== '..' && !/^__.*__$/.test(s);
const fail = message => { throw new Error(message); };
function selection(value, allowed) {
  if (!Array.isArray(value) || !value.length || value.length > allowed.length ||
      value.some(x => !allowed.includes(x))) fail('Choose valid assignments.');
  return [...new Set(value)];
}
function validateSettings(data,catalog={classes:CLASSES,subjects:SUBJECTS}) {
  const p = data?.permissions;
  if (!p || typeof p!=='object' || Array.isArray(p) ||
      REQUIRED_FLAGS.some(k => typeof p[k] !== 'boolean') ||
      Object.keys(p).some(k => !FLAGS.includes(k) || typeof p[k]!=='boolean')) fail('Invalid permission settings.');
  return {
    classes: selection(data.classes, catalog.classes), subjects: selection(data.subjects, catalog.subjects),
    permissions: {
      viewStudents: p.viewStudents, manageAttendance: p.manageAttendance,
      manageMarks: p.manageMarks, manageTimetable: p.manageTimetable===true, sendNotifications: p.sendNotifications===true,
      viewFees: false, collectFees: false, viewRevenue: false
    }
  };
}
function learnerScope(data,catalog={classes:CLASSES,subjects:SUBJECTS}) {
  if (!data || !Object.hasOwn(MODES, data.mode) || !C.allowedLabel(data.className,catalog?.classes??null))
    fail('Choose a valid class and module.');
  const mode = data.mode, className = data.className;
  if (mode === 'roster') return { mode, className };
  if (!C.allowedLabel(data.subject,catalog?.subjects??null)) fail('Choose an assigned subject.');
  const scope = { mode, className, subject: data.subject };
  if (mode === 'attendance') {
    const date = data.date;
    if (typeof date !== 'string' || !/^20\d\d-\d\d-\d\d$/.test(date)) fail('Invalid date.');
    const parsed = new Date(date + 'T00:00:00Z');
    if (!Number.isFinite(parsed.getTime()) || parsed.toISOString().slice(0,10) !== date) fail('Invalid date.');
    return { ...scope, date };
  }
  const examName = typeof data.examName === 'string' ? data.examName.trim() : '';
  if (!examName || examName.length > 80 || /[\/\u0000-\u001f]/.test(examName))
    fail('Enter a valid exam name (1–80 characters, no slash).');
  return { ...scope, examName };
}
function authorized(m, uid, email, s) {
  return A.teacherReady(m) && m.uid === uid && m.role === 'teacher' &&
    validId(m.ownerUid) && m.ownerUid !== uid &&
    typeof m.loginId === 'string' && /^EDU-T-[A-Z0-9]{12}$/.test(m.loginId) &&
    email === m.loginId.toLowerCase() + '@' + DOMAIN &&
    m.permissions?.[MODES[s.mode]] === true &&
    Array.isArray(m.classes) && m.classes.includes(s.className) &&
    (s.mode === 'roster' || (Array.isArray(m.subjects) && m.subjects.includes(s.subject)));
}
function eligible(student, s) {
  return !A.archived(student) && student.class === s.className &&
    (s.mode === 'roster' || (Array.isArray(student.subjects) && student.subjects.includes(s.subject)));
}
function learnerRow(id, data) {
  return { id, name: typeof data.name === 'string' ? data.name : '',
    roll: typeof data.roll === 'number' || typeof data.roll === 'string' ? String(data.roll) : '' };
}
function recordId(owner, student, s) {
  return s.mode === 'attendance'
    ? owner + '_' + student + '_' + s.date + '_' + s.subject
    : [owner, student, s.className, s.subject, s.examName].join('_').replaceAll(' ', '_');
}
function matchingRecord(d, owner, sid, s) {
  return d && d.userId === owner && d.studentId === sid && d.class === s.className &&
    d.subject === s.subject &&
    (s.mode === 'attendance' ? d.dateStr === s.date : d.examName === s.examName);
}
function validateEdits(data, s) {
  const edits = data?.edits;
  if (s.mode === 'roster' || !Array.isArray(edits) || !edits.length || edits.length > MAX_CLASS)
    fail('Choose at least one change.');
  const seen = new Set();
  return edits.map(e => {
    if (!e || !validId(e.id) || seen.has(e.id) ||
        !(e.version === null || (typeof e.version === 'string' && /^\d+:\d+$/.test(e.version))))
      fail('Invalid or repeated student record.');
    seen.add(e.id);
    if (s.mode === 'attendance') {
      if (!STATUS.includes(e.status)) fail('Invalid attendance status.');
      return { id:e.id, version:e.version, status:e.status };
    }
    if (!Number.isInteger(e.totalMarks) || e.totalMarks < 1 || e.totalMarks > MAX_TOTAL ||
        !Number.isInteger(e.marks) || e.marks < 0 || e.marks > e.totalMarks)
      fail('Marks must be between zero and total marks.');
    return { id:e.id, version:e.version, marks:e.marks, totalMarks:e.totalMarks };
  });
}
module.exports = { FLAGS, MAX_CLASS, STATUS, validateSettings, learnerScope, authorized,
  eligible, learnerRow, recordId, matchingRecord, validateEdits };
