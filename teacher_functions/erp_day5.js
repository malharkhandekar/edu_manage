'use strict';
const A=require('./account_security'), P=require('./erp_day5_logic'), S=require('./student_identity'), D=require('./student_dashboard_logic');
const {Timestamp,FieldPath}=require('firebase-admin/firestore');
const C=require('./institute_catalog');
const Q=require('./reminder_queue'),{randomUUID}=require('node:crypto');
const own=(db,uid)=>db.collection('users').doc(uid);
const account=(db,uid,sid)=>db.collection('portal_internal').doc(uid).collection('student_accounts').doc(sid);
const member=(db,uid)=>db.collection('portal_access').doc(uid);
const policy=(db,uid)=>db.collection('erp_reminder_settings').doc(uid);
const slots=(db,uid)=>own(db,uid).collection('erp_timetable');
const messages=(db,uid,key)=>own(db,uid).collection('erp_announcements').doc(key).collection('messages');

async function studentTimetable(db,tx,owner,student){
  if(!C.validLabel(student.class))return [];
  const snap=await tx.get(slots(db,owner).where('className','==',student.class).limit(P.MAX_SLOTS+1));
  if(snap.size>P.MAX_SLOTS)return null;
  return P.sortedSlots(snap.docs.map(d=>P.slotProjection(d.id,d.data()))
    .map(({teacherUid,version,...safe})=>safe));
}
async function studentAnnouncements(db,tx,owner,sid,student){
  if(!C.validLabel(student.class))return [];
  const [group,direct]=await Promise.all([
    tx.get(messages(db,owner,P.audience(student.class,null)).orderBy('createdAt','desc').limit(50)),
    tx.get(messages(db,owner,P.audience(student.class,sid)).orderBy('createdAt','desc').limit(50)),
  ]);
  return [...group.docs,...direct.docs].filter(d=>d.data().className===student.class)
    .map(d=>D.noticeProjection(d.data()));
}
function register({onCall,onSchedule,HttpsError,opts,db,auth,requireOwner,failValidation}){
  const err=(code,msg)=>new HttpsError(code,msg);
  const deny=()=>err('permission-denied','This action is not permitted for your assigned class or account.');
  async function actor(request,flag,className,subject){
    if(!request.auth)throw err('unauthenticated','Sign in again.');
    const uid=request.auth.uid, u=await auth.getUser(uid);
    const m=(await member(db,uid).get()).data();
    if(!m){await requireOwner(request);const cat=await C.load(db,uid);
      if(!cat.classes.includes(className)||(subject&&!cat.subjects.includes(subject)))throw err('invalid-argument','Choose an institute batch and subject.');
      return {uid,owner:uid,role:'owner',token:request.auth.token,u};}
    if(!A.freshSession(request.auth.token,u,m)||!P.teacherScope(m,uid,u.email,flag,className))throw deny();
    return {uid,owner:m.ownerUid,role:'teacher',classes:m.classes,subjects:m.subjects,flag,className,u,token:request.auth.token};
  }
  async function verify(tx,a){
    const m=(await tx.get(member(db,a.uid))).data();
    if(a.role==='owner'){
      const profile=(await tx.get(own(db,a.uid))).data();
      if(m||!profile||profile.uid!==a.uid||!['admin','owner'].includes(profile.role))throw deny();
      return a;
    }
    if(!A.freshSession(a.token,a.u,m)||!P.teacherScope(m,a.uid,a.u.email,a.flag,a.className)||m.ownerUid!==a.owner)throw deny();
    return {...a,classes:m.classes,subjects:m.subjects,name:String(m.name??'Teacher')};
  }
  async function teachers(tx,a,cls){
    if(a.role==='teacher')return [{uid:a.uid,name:a.name,subjects:a.subjects}];
    const snap=await tx.get(own(db,a.owner).collection('teachers').limit(201));
    if(snap.size>200)throw err('resource-exhausted','Teacher list needs pagination.');
    return snap.docs.filter(d=>d.data().active===true&&d.data().classes?.includes(cls))
      .map(d=>({uid:d.id,name:String(d.data().name??'Teacher'),subjects:d.data().subjects??[]}));
  }
  const eduListTimetable=onCall(opts,async req=>{
    const cls=failValidation(()=>P.cls(req.data?.className,null)), a=await actor(req,'manageTimetable',cls);
    return db.runTransaction(async tx=>{
      const who=await verify(tx,a);
      const [list,instructors]=await Promise.all([tx.get(slots(db,a.owner).where('className','==',cls).limit(P.MAX_SLOTS+1)),teachers(tx,who,cls)]);
      if(list.size>P.MAX_SLOTS)throw err('resource-exhausted','Timetable limit reached.');
      return {rows:P.sortedSlots(list.docs.map(d=>({...P.slotProjection(d.id,d.data()),canEdit:P.canEditSlot(who,d.data(),null)}))),teachers:instructors};
    });
  });
  const eduSaveTimetable=onCall(opts,async req=>{
    const v=failValidation(()=>P.slot(req.data,null)),a=await actor(req,'manageTimetable',v.className,v.subject);
    return db.runTransaction(async tx=>{
      const who=await verify(tx,a);
      const guard=own(db,a.owner).collection('erp_meta').doc('timetable_guard');
      const all=slots(db,a.owner),ref=all.doc(v.id);
      const [g,old,snap]=await Promise.all([tx.get(guard),tx.get(ref),tx.get(all.limit(P.MAX_SLOTS+1))]);
      if(snap.size>P.MAX_SLOTS||(!old.exists&&snap.size===P.MAX_SLOTS))throw err('resource-exhausted','500 timetable slots per institute pilot limit.');
      const previous=old.data();
      if(old.exists&&previous.className!==v.className)throw err('invalid-argument','Delete and recreate to move a slot to another class.');
      if(!P.canEditSlot(who,previous,v))throw deny();
      if((previous?.version??null)!==v.version)throw err('aborted','Timetable changed. Refresh first.');
      let teacherName='';
      if(v.teacherUid){
        const t=(await tx.get(own(db,a.owner).collection('teachers').doc(v.teacherUid))).data();
        if(!t||t.active!==true||!t.classes?.includes(v.className)||!t.subjects?.includes(v.subject))throw err('failed-precondition','Teacher is not assigned to this class and subject.');
        teacherName=String(t.name??'Teacher').slice(0,100);
      }else if(who.role!=='owner')throw deny();
      if(snap.docs.some(d=>d.id!==v.id&&P.overlaps(d.data(),v)))throw err('already-exists','Time clashes with another class or teacher slot.');
      const {id,version,...fields}=v;
      tx.set(ref,{...fields,teacherName,version:(version??0)+1});
      tx.set(guard,{revision:Number(g.data()?.revision??0)+1});
      return {saved:true};
    });
  });
  const eduDeleteTimetable=onCall(opts,async req=>{
    const cls=failValidation(()=>P.cls(req.data?.className,null)), id=req.data?.id,version=req.data?.version;
    if(!P.id(id)||!Number.isSafeInteger(version))throw err('invalid-argument','Invalid slot.');
    const a=await actor(req,'manageTimetable',cls);
    return db.runTransaction(async tx=>{
      const who=await verify(tx,a),ref=slots(db,a.owner).doc(id), guard=own(db,a.owner).collection('erp_meta').doc('timetable_guard');
      const [d,g]=await Promise.all([tx.get(ref),tx.get(guard)]);
      if(!d.exists)return {deleted:true};
      if(d.data().className!==cls||!P.canEditSlot(who,d.data(),null))throw deny();
      if(d.data().version!==version)throw err('aborted','Timetable changed. Refresh first.');
      tx.delete(ref);tx.set(guard,{revision:Number(g.data()?.revision??0)+1});return {deleted:true};
    });
  });
  const eduAnnouncementRoster=onCall(opts,async req=>{
    const cls=failValidation(()=>P.cls(req.data?.className,null)),a=await actor(req,'sendNotifications',cls);
    return db.runTransaction(async tx=>{
      await verify(tx,a);
      const snap=await tx.get(own(db,a.owner).collection('students').where('class','==',cls).limit(201));
      if(snap.size>200)throw err('resource-exhausted','Class exceeds pilot limit.');
      return {rows:snap.docs.filter(d=>!A.archived(d.data())).map(d=>({id:d.id,name:String(d.data().name??''),roll:String(d.data().roll??'')}))};
    });
  });
  const eduSendAnnouncement=onCall(opts,async req=>{
    const v=failValidation(()=>P.announcement(req.data,null)),a=await actor(req,'sendNotifications',v.className);
    return db.runTransaction(async tx=>{
      const who=await verify(tx,a);
      if(v.studentId){
        const s=(await tx.get(own(db,a.owner).collection('students').doc(v.studentId))).data();
        if(A.archived(s)||s.class!==v.className)throw deny();
      }
      const ref=messages(db,a.owner,P.audience(v.className,v.studentId)).doc(v.requestId);
      const old=await tx.get(ref);
      if(old.exists){
        if(old.data().senderUid!==a.uid||old.data().title!==v.title||old.data().message!==v.message)throw err('already-exists','Message ID already used.');
        return {sent:true,duplicate:true};
      }
      const sender=who.role==='teacher'?who.name:'Institute';
      tx.create(ref,{className:v.className,title:v.title,message:v.message,kind:'notice',senderUid:a.uid,senderName:sender,createdAt:Timestamp.now()});
      return {sent:true};
    });
  });
  // Owner opt-in and deterministic weekly reminders. Financial details are
  // derived from the ledger, never exposed to a teacher or a whole class.
  const eduFeeReminderSettings=onCall(opts,async req=>{
    const owner=await requireOwner(req), data=(await policy(db,owner).get()).data();
    return {enabled:data?.enabled===true,lastRun:data?.lastRun??null,lastSent:data?.lastSent??null,lastSkipped:data?.lastSkipped??null};
  });
  const eduSetFeeReminderSettings=onCall(opts,async req=>{
    const owner=await requireOwner(req);
    if(typeof req.data?.enabled!=='boolean')throw err('invalid-argument','Select enabled or disabled.');
    const ref=policy(db,owner);
    await db.runTransaction(async tx=>{
      const prior=(await tx.get(ref)).data(), enabled=req.data.enabled;
      tx.set(ref,Q.enable(prior,enabled,Date.now()),{merge:true});
    });
    return {saved:true};
  });
  async function remind(owner,sid,job=null){
    return db.runTransaction(async tx=>{
      const week=P.weekKey();
      if(job&&job.queueWeek!==week)return 'stale';
      const i=account(db,owner,sid),ref=i.collection('notices').doc('auto-fee-'+week);
      const [p,a,s,old]=await Promise.all([tx.get(policy(db,owner)),tx.get(i),tx.get(own(db,owner).collection('students').doc(sid)),tx.get(ref)]);
      if(!p.data()?.enabled)return 'disabled';
      if(job&&!Q.current(p.data(),job))return 'stale';
      const record=a.data(),student=s.data();
      if(!record||A.archived(student)||!record.active||record.status!=='ready'||!P.id(record.uid))return 'skipped';
      const m=(await tx.get(member(db,record.uid))).data();
      if(!S.profileForStudent(record.uid,S.emailFor(record.loginId),m,record,student)||m.ownerUid!==owner||m.studentId!==sid||m.mustChangePassword!==false||record.mustChangePassword!==false)return 'skipped';
      const ap=D.permissions(record.studentPermissions),mp=D.permissions(m.studentPermissions);
      if(!ap.viewFees||!ap.viewNotices||!mp.viewFees||!mp.viewNotices)return 'skipped';
      if(old.exists)return 'duplicate';
      const ledger=await tx.get(own(db,owner).collection('fees').where('studentId','==',sid).limit(D.LIMITS.fees+1));
      if(ledger.size>D.LIMITS.fees)return 'skipped';
      const bill=D.fees(student,ledger.docs.map(d=>d.data()),owner,sid);
      if(!bill.configured||bill.pending<=0)return 'skipped';
      tx.create(ref,{kind:'feeReminder',title:'Weekly course fee reminder',message:'Your synced course fee balance is ₹'+bill.pending+'. Please contact your institute to confirm payment arrangements. Balance may change after later payments.',createdAt:Timestamp.now()});
      return 'sent';
    });
  }
  const eduRunFeeReminder=onCall(opts,async req=>{
    const owner=await requireOwner(req),sid=req.data?.studentId;
    if(!P.id(sid))throw err('invalid-argument','Choose a student.');
    return {result:await remind(owner,sid)};
  });
  const eduWeeklyFeeReminders=onSchedule({schedule:'0 9-20 * * *',timeZone:'Asia/Kolkata',region:opts.region,timeoutSeconds:540,maxInstances:1},async()=>{
    // Hourly daytime backlog processing, beginning at 09:00 IST.
    // A claim pushes the institute behind other due institutes on failure.
    const now=Date.now(), due=await db.collection('erp_reminder_settings').where('nextRun','<=',now).where('nextRun','>',0).orderBy('nextRun').limit(Q.INSTITUTES).get();
    for(const d of due.docs){
      // Leave time before the function deadline; untouched institutes stay due.
      if(Date.now()-now>420_000)break;
      const owner=d.id;
      try{
        const job=await db.runTransaction(async tx=>{
          const p=(await tx.get(d.ref)).data();
          const next=Q.claim(p,Date.now(),randomUUID());
          if(next)tx.set(d.ref,next,{merge:true});
          return next;
        });
        if(!job)continue;
        let user;
        try{user=await auth.getUser(owner);}catch(e){if(e.code!=='auth/user-not-found')throw e;}
        const [profile,managed]=await Promise.all([own(db,owner).get(),member(db,owner).get()]);
        if(!user||user.disabled||require('./validation').isManaged(user.email)||managed.exists||profile.data()?.uid!==owner||!['owner','admin'].includes(profile.data()?.role)){
          await db.runTransaction(async tx=>{
            const p=(await tx.get(d.ref)).data();
            if(Q.current(p,job))tx.set(d.ref,Q.enable(p,false,Date.now()),{merge:true});
          });
          continue;
        }
        let query=db.collection('portal_internal').doc(owner).collection('student_accounts').orderBy(FieldPath.documentId());
        if(job.queueCursor)query=query.startAfter(job.queueCursor);
        const page=await query.limit(Q.PAGE_SIZE+1).get(),items=page.docs.slice(0,Q.PAGE_SIZE);
        const result=await Q.work(items,async item=>{
          if(Date.now()-now>450_000)throw Error('Reminder batch reached time budget.');
          return remind(owner,item.id,job);
        });
        await db.runTransaction(async tx=>{
          const p=(await tx.get(d.ref)).data();
          const next=Q.finish(p,job,{...result,cursor:items.at(-1)?.id??null,more:page.size>Q.PAGE_SIZE,now:Date.now()});
          if(next)tx.set(d.ref,next,{merge:true});
        });
      }catch(_){
        // No student, owner identity or financial details in logs.
        console.warn('Weekly reminder page needs retry.');
      }
    }
  });
  return {eduListTimetable,eduSaveTimetable,eduDeleteTimetable,eduAnnouncementRoster,eduSendAnnouncement,
    eduFeeReminderSettings,eduSetFeeReminderSettings,eduRunFeeReminder,eduWeeklyFeeReminders};
}
module.exports={register,studentTimetable,studentAnnouncements};
