import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'local_types.dart';
import 'fee_logic.dart';

class CloudSync {
  final String uid;
  CloudSync(this.uid);
  FirebaseFirestore get db => FirebaseFirestore.instance;
  CollectionReference<Map<String,dynamic>> collection(String name) =>
      db.collection('users').doc(uid).collection(name);

  void _checkOwner() {
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Account changed during sync.');
    }
  }

  int _revision(Map<String,dynamic>? data, String key) =>
      (data?[key] as num?)?.toInt() ?? 0;

  void _mark(Transaction tx, DocumentReference<Map<String,dynamic>> marker,
      LocalRecord op) {
    tx.set(marker, {'kind':op['kind'], 'createdAt':FieldValue.serverTimestamp()});
  }

  void _write(Transaction tx, LocalPatch patch) {
    final ref=collection(patch.collection).doc(patch.id);
    if (patch.data == null) {
      tx.delete(ref);
    } else {
      tx.set(ref, patch.data!, SetOptions(merge: patch.merge));
    }
  }

  /// Positive validation conflicts are returned as strings, rather than
  /// throwing from the transaction callback (important on Flutter Web).
  Future<String> apply(LocalRecord op) async {
    _checkOwner();
    switch(op['kind']) {
      case 'addStudent':
      case 'editStudent': return _student(op);
      case 'fee': return _fee(op);
      case 'records':
      case 'deleteStudent': return _records(op);
      default: return 'conflict:Unknown queued action';
    }
  }

  Future<String> _student(LocalRecord op) async {
    final payload=Map<String,dynamic>.from(op['payload'] as Map);
    final id=payload['studentId'] as String;
    final target=payload['class'] as String;
    final requested=parseLocalRoll(payload['requestedRoll']);
    final add=op['kind']=='addStudent';
    final students=collection('students');
    final ref=students.doc(id);
    final guard=collection('roll_counters').doc('allocation');
    final marker=collection('sync_operations').doc(op['id'] as String);
    for(var attempt=0;attempt<5;attempt++){
      _checkOwner();
      final before=await guard.get(const GetOptions(source:Source.server));
      final rev=_revision(before.data(),'revision');
      final classmates=await students.where('class',isEqualTo:target)
          .get(const GetOptions(source:Source.server));
      final result=await db.runTransaction<String>((tx) async {
        final done=await tx.get(marker);
        if(done.exists)return 'ok';
        final state=await tx.get(guard);
        if(_revision(state.data(),'revision')!=rev)return 'retry';
        final currentSnap=await tx.get(ref);
        final current=currentSnap.data();
        if(add && currentSnap.exists)return 'conflict:Student ID already exists.';
        if(!add && !currentSnap.exists)return 'conflict:Student was removed on another device.';
        if(!add){
          final expected=Map<String,dynamic>.from(payload['expected'] as Map);
          for(final k in ['name','parent','phone','class']){
            if((current?[k]?.toString()??'')!=(expected[k]?.toString()??'')){
              return 'conflict:Student details changed on another device. Review the edit.';
            }
          }
          final expectedRoll=parseLocalRoll(expected['roll']);
          if(expectedRoll!=null && expectedRoll!=parseLocalRoll(current?['roll'])){
            return 'conflict:Student roll changed on another device.';
          }
        }
        final counters=<String,int>{};
        final raw=state.data()?['lastRollByClass'];
        if(raw is Map){for(final e in raw.entries){final v=parseLocalRoll(e.value);if(v!=null)counters[e.key.toString()]=v;}}
        void remember(String cls,int? roll){
          if(roll!=null && roll>(counters[cls]??0))counters[cls]=roll;
        }
        for(final doc in classmates.docs) remember(target,parseLocalRoll(doc.data()['roll']));
        final oldClass=current?['class']?.toString()??'';
        final oldRoll=parseLocalRoll(current?['roll']);
        if(oldClass.isNotEmpty)remember(oldClass,oldRoll);
        int? roll=requested;
        if(!add && roll==null && oldClass==target)roll=oldRoll;
        if(roll==null){
          final last=counters[target]??0;
          if(last>=2147483647)return 'conflict:Roll limit reached.';
          roll=last+1;
        }
        for(final doc in classmates.docs){
          if(doc.id!=id && parseLocalRoll(doc.data()['roll'])==roll){
            return 'conflict:Roll $roll is already in $target. Review the student edit.';
          }
        }
        remember(target,roll);
        final values=Map<String,dynamic>.from(payload['values'] as Map);
        values.addAll({'studentId':id,'class':target,'roll':roll});
        tx.set(ref,values,SetOptions(merge:!add));
        tx.set(guard,{'revision':rev+1,'lastRollByClass':counters,
          'updatedAt':FieldValue.serverTimestamp()},SetOptions(merge:true));
        _mark(tx,marker,op);
        return 'ok';
      });
      if(result!='retry')return result;
    }
    return 'retry';
  }

  Future<String> _fee(LocalRecord op) async {
    final p=Map<String,dynamic>.from(op['payload'] as Map);
    final sid=p['studentId'] as String;
    final studentRef=collection('students').doc(sid);
    final fees=collection('fees');
    final month=p['month'] as int,year=p['year'] as int;
    final canonical=fees.doc('${sid}_${year}_${month.toString().padLeft(2,'0')}');
    final marker=collection('sync_operations').doc(op['id'] as String);
    for(var attempt=0;attempt<5;attempt++){
      _checkOwner();
      final before=await studentRef.get(const GetOptions(source:Source.server));
      final rev=_revision(before.data(),'feeRevision');
      final ledger=await fees.where('studentId',isEqualTo:sid)
          .get(const GetOptions(source:Source.server));
      final refs=<String,DocumentReference<Map<String,dynamic>>>{
        for(final doc in ledger.docs)doc.id:doc.reference,canonical.id:canonical,
      };
      final result=await db.runTransaction<String>((tx) async{
        final done=await tx.get(marker);
        if(done.exists)return 'ok';
        final current=await tx.get(studentRef);
        if(!current.exists)return 'conflict:Student was removed. Review payment.';
        if(_revision(current.data(),'feeRevision')!=rev)return 'retry';
        final records=<String,LocalRecord>{};
        for(final e in refs.entries){
          final doc=await tx.get(e.value);
          if(doc.exists){
            final row=doc.data()!;
            if(row['studentId']!=sid)return 'conflict:Invalid fee record owner.';
            records[e.key]=row;
          }
        }
        List<LocalPatch> patches;
        try{
          patches=feePlan(uid:uid,sid:sid,student:current.data()!,records:records,
              month:month,year:year,opId:op['id'] as String,
              amount:p['amount'] as int?,chosenSubjects:List<String>.from(p['subjects']??[]),
              expectedUndoAmount:p['undoAmount'] as int?);
        }catch(e){return 'conflict:$e';}
        if(patches.length>450)return 'conflict:Too many fee records for one transaction.';
        for(final patch in patches)_write(tx,patch);
        _mark(tx,marker,op);
        return 'ok';
      });
      if(result!='retry')return result;
    }
    return 'retry';
  }

  Future<String> _records(LocalRecord op) async {
    final marker=collection('sync_operations').doc(op['id'] as String);
    final patches=(op['patches'] as List).map((v)=>LocalPatch.fromMap(v as Map)).toList();
    final expected=List<dynamic>.from(op['expected']??[]);
    return db.runTransaction<String>((tx) async {
      final done=await tx.get(marker);
      if(done.exists)return 'ok';
      for(var i=0;i<patches.length;i++){
        final p=patches[i];
        final doc=await tx.get(collection(p.collection).doc(p.id));
        final actual=doc.data();
        final exp=expected[i] as Map?;
        if(p.collection=='students' && p.data==null){
          if(!doc.exists)continue;
          if(exp==null)return 'conflict:Student deletion requires review.';
          for(final k in ['name','parent','phone','class','fees','pendingFees']){
            if((actual?[k]?.toString()??'')!=(exp[k]?.toString()??'')){
              return 'conflict:Student changed on another device. Review deletion.';
            }
          }
          final priorRoll=parseLocalRoll(exp['roll']);
          if(priorRoll!=null && priorRoll!=parseLocalRoll(actual?['roll'])) {
            return 'conflict:Student roll changed on another device. Review deletion.';
          }
        } else {
          final keys=p.collection=='attendance'?['status']:['marks','totalMarks'];
          for(final k in keys){
            if(actual?[k]!=exp?[k] && actual?[k]!=p.data?[k]){
              return 'conflict:${p.collection} changed on another device. Review existing records.';
            }
          }
        }
      }
      // Resolve the current student name and permanent roll on the server.
      final students=<String,LocalRecord>{};
      for(final p in patches){
        final sid=p.data?['studentId']?.toString();
        if(sid==null || students.containsKey(sid))continue;
        final student=await tx.get(collection('students').doc(sid));
        if(!student.exists)return 'conflict:Student missing while syncing ${p.collection}.';
        students[sid]=student.data()!;
      }
      for(final p in patches){
        final row=p.data;
        if(row==null){_write(tx,p);continue;}
        final student=students[row['studentId']?.toString()];
        final resolved=Map<String,dynamic>.of(row);
        if(student!=null){
          resolved['studentName']=student['name']??row['studentName'];
          if(student['class']==row['class']){
            resolved['studentRoll']=student['roll']??row['studentRoll'];
          }
          if(p.collection=='attendance')resolved['parentPhone']=student['phone']??'';
          if(p.collection=='marks')resolved['phone']=student['phone']??'';
        }
        _write(tx,LocalPatch(p.collection,p.id,resolved,merge:p.merge));
      }
      _mark(tx,marker,op);
      return 'ok';
    });
  }
}
