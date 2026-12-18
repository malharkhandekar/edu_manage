'use strict';
const {FieldPath}=require('firebase-admin/firestore');
const {randomUUID}=require('node:crypto');
const A=require('./account_security');
// Scan a small, persisted page of private account indexes. Missing/archived
// learners are denied by existing portal checks even before this repair runs.
// A Firestore lease protects against overlapping jobs and process restarts.
function createMaintenance({db,archiveAccount,reminders}){
  const ref=db.collection('erp_render_meta').doc('orphan_sweep');
  return async()=>{
    const token=randomUUID(),now=Date.now();
    const claim=await db.runTransaction(async tx=>{
      const v=(await tx.get(ref)).data()??{};
      if(Number(v.leaseUntil)>now)return null;
      tx.set(ref,{leaseToken:token,leaseUntil:now+20*60_000},{merge:true});
      return {cursor:typeof v.cursor==='string'?v.cursor:null};
    });
    if(!claim)throw Error('Maintenance lease active');
    let cursor=claim.cursor;
    try{
      let query=db.collectionGroup('student_accounts').orderBy(FieldPath.documentId());
      if(cursor&&/^portal_internal\/[^/]+\/student_accounts\/[^/]+$/.test(cursor))query=query.startAfter(db.doc(cursor));
      const page=await query.limit(50).get();
      const items=page.docs.filter(d=>/^portal_internal\/[^/]+\/student_accounts\/[^/]+$/.test(d.ref.path));
      if(items.length){
        const learners=await db.getAll(...items.map(d=>db.doc('users/'+d.ref.parent.parent.id+'/students/'+d.id)));
        for(let i=0;i<items.length;i++){
          const d=items[i],a=d.data();
          if(A.archived(learners[i].data())&&!(a.archived===true&&a.active===false&&a.archiveComplete===true)){
            await archiveAccount(d.ref.parent.parent.id,d.id,true);
          }
        }
      }
      cursor=page.size===50?page.docs.at(-1).ref.path:null;
      await db.runTransaction(async tx=>{
        if((await tx.get(ref)).data()?.leaseToken===token)tx.update(ref,{cursor});
      });
      await reminders();
    }finally{
      await db.runTransaction(async tx=>{
        if((await tx.get(ref)).data()?.leaseToken===token)tx.update(ref,{leaseUntil:0,leaseToken:null});
      });
    }
  };
}
module.exports={createMaintenance};
