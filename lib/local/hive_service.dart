import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hive/hive.dart';
import 'local_types.dart';
import 'cloud_sync.dart';
import 'fee_logic.dart';

export 'local_types.dart';

/// An account-scoped local database. Each durable state write contains both
/// the confirmed snapshot and the pending operations. Never acknowledge a
/// user action before Hive commits it.
class HiveService {
  static final _sessions = <String, Future<HiveService>>{};
  static HiveService? _current;
  static HiveService get current {
    final store = _current;
    if (store == null || store.uid != FirebaseAuth.instance.currentUser?.uid) {
      throw StateError('Local database is not ready for this account.');
    }
    return store;
  }

  static Future<HiveService> openFor(String uid) async {
    try {
      return await _sessions.putIfAbsent(uid, () async {
      final storage = const FlutterSecureStorage();
      final keyName = 'edumanage_local_key_$uid';
      var encoded = await storage.read(key:keyName);
      if(encoded==null){
        encoded=base64Encode(Hive.generateSecureKey());
        await storage.write(key:keyName,value:encoded);
      }
      final safeUid=utf8.encode(uid).map((x)=>x.toRadixString(16).padLeft(2,'0')).join();
      final box=await Hive.openBox<String>('edu_local_v1_$safeUid',
          encryptionCipher:HiveAesCipher(base64Decode(encoded)));
      final store=HiveService._(uid,box);
      store._restore();
      if(FirebaseAuth.instance.currentUser?.uid==uid){
        _current=store;
        store._start();
      }
      return store;
    }).then((store){
      if(FirebaseAuth.instance.currentUser?.uid!=uid) {
        throw StateError('Account changed before local storage opened.');
      }
      if(_current!=store || !store._active){
        _current?.stop();
        _current=store;
        store._start();
      }
      return store;
      });
    } catch (_) {
      _sessions.remove(uid);
      rethrow;
    }
  }

  static void accountChanged(String? uid) {
    if(_current!=null && _current!.uid!=uid){
      _current!.stop();
      _current=null;
    }
  }

  final String uid;
  final Box<String> _box;
  late final CloudSync _cloud=CloudSync(uid);
  LocalCollections _base=emptyCollections();
  List<LocalRecord> _ops=[];
  Set<String> _loaded={};
  final _changes=StreamController<void>.broadcast();
  final _subscriptions=<StreamSubscription<QuerySnapshot<Map<String,dynamic>>>>[];
  Timer? _timer;
  bool _active=false,_pumping=false;
  String? _lastError;
  Future<void> _tail=Future.value();
  HiveService._(this.uid,this._box);

  Stream<void> get changes => _changes.stream;
  bool get ready => localModules.every(_loaded.contains);
  int get pendingCount=>_ops.length;
  bool get syncing=>_pumping;
  String? get blockedMessage=>_ops.isNotEmpty?_ops.first['blocked'] as String?:null;
  String? get lastError=>_lastError;
  String? get firstPendingKind=>_ops.isEmpty?null:_ops.first['kind'] as String?;
  bool get _owner=>_active && FirebaseAuth.instance.currentUser?.uid==uid;

  void _restore(){
    final raw=_box.get('state');
    if(raw==null)return;
    final state=decodeLocal(jsonDecode(raw)) as Map;
    final db=state['base'] as Map? ?? {};
    for(final module in localModules){
      final records=db[module] as Map? ?? {};
      _base[module]={
        for(final e in records.entries)e.key.toString():Map<String,dynamic>.from(e.value as Map),
      };
    }
    _loaded=Set<String>.from(state['loaded']??[]);
    _ops=(state['ops'] as List? ?? []).map((v)=>Map<String,dynamic>.from(v as Map)).toList();
  }

  Future<T> _lock<T>(Future<T> Function() action){
    final result=_tail.then((_)=>action());
    _tail=result.then<void>((_) {},onError:(Object _,StackTrace __){});
    return result;
  }

  Future<void> _commit(LocalCollections base,List<LocalRecord> ops,Set<String> loaded) async{
    final value=jsonEncode(encodeLocal({'base':base,'ops':ops,'loaded':loaded.toList()}));
    await _box.put('state',value);
    _base=base;
    _ops=ops;
    _loaded=loaded;
    if(!_changes.isClosed)_changes.add(null);
  }

  LocalCollections _view(){
    final result=copyCollections(_base);
    for(final op in _ops){
      applyPatches(result,(op['patches'] as List).map((v)=>LocalPatch.fromMap(v as Map)));
    }
    return result;
  }

  void _start(){
    if(_active)return;
    _active=true;
    for(final module in localModules){
      _subscriptions.add(_cloud.collection(module).snapshots(includeMetadataChanges:true).listen(
        (snapshot){
          // A partial offline Firestore cache must never replace the Hive snapshot.
          if(!_owner || snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites)return;
          unawaited(_lock(() async {
            if(!_owner)return;
            final next=copyCollections(_base);
            next[module]={for(final doc in snapshot.docs)doc.id:doc.data()};
            await _commit(next,List.of(_ops),{..._loaded,module});
          }).catchError((Object e){_lastError='Local storage: $e';_changes.add(null);}));
        },
        onError:(Object e){_lastError='Cloud read: $e';_changes.add(null);},
      ));
    }
    _timer=Timer.periodic(const Duration(seconds:8),(_)=>unawaited(syncNow()));
    unawaited(syncNow());
  }

  void stop(){
    _active=false;
    _timer?.cancel();
    for(final sub in _subscriptions){unawaited(sub.cancel());}
    _subscriptions.clear();
  }

  String newId()=>_cloud.collection('sync_operations').doc().id;

  void _requireReady(){
    if(!_owner)throw StateError('Please sign in to this account again.');
    if(!ready)throw StateError('Complete the first online sync before saving records.');
    if(blockedMessage!=null)throw StateError('Resolve the pending sync conflict first.');
  }

  Future<void> _enqueue(LocalRecord op) async{
    await _commit(copyCollections(_base),[..._ops,op],{..._loaded});
  }

  Future<String> addStudent(LocalRecord input) async {
    final id=_cloud.collection('students').doc().id;
    final opId=newId();
    final temporary='TEMP-${id.substring(0,6)}';
    final data=<String,dynamic>{...input,'studentId':id,'roll':temporary,'createdAt':Timestamp.now(),'userId':uid};
    await _lock(() async{
      _requireReady();
      await _enqueue({'id':opId,'kind':'addStudent',
        'payload':{'studentId':id,'class':data['class'],'values':data},
        'patches':[LocalPatch('students',id,data,merge:false).toMap()]});
    });
    unawaited(syncNow());
    return temporary;
  }

  Future<void> editStudent(String id,LocalRecord original,LocalRecord changes,
      String targetClass,int? requestedRoll) async{
    await _lock(() async{
      _requireReady();
      final view=_view();
      final row=view['students']![id];
      if(row==null)throw StateError('Student no longer exists locally.');
      for(final key in ['name','parent','phone','class']){
        if((row[key]?.toString()??'')!=(original[key]?.toString()??'')){
          throw StateError('Student changed. Reopen the edit screen.');
        }
      }
      final originalRoll=parseLocalRoll(original['roll']);
      if(originalRoll!=null && originalRoll!=parseLocalRoll(row['roll'])){
        throw StateError('Student roll changed. Reopen the edit screen.');
      }
      if(requestedRoll!=null){
        for(final e in view['students']!.entries){
          if(e.key!=id && e.value['class']==targetClass && parseLocalRoll(e.value['roll'])==requestedRoll){
            throw StateError('Roll $requestedRoll already exists in $targetClass.');
          }
        }
      }
      final roll=requestedRoll ?? row['roll'];
      final data=<String,dynamic>{...changes,'class':targetClass,'roll':roll};
      await _enqueue({'id':newId(),'kind':'editStudent',
        'payload':{'studentId':id,'class':targetClass,'requestedRoll':requestedRoll,
          'expected':row,'values':changes},
        'patches':[LocalPatch('students',id,data).toMap()]});
    });
    unawaited(syncNow());
  }

  Future<void> deleteStudent(String id) async{
    await _lock(() async{
      _requireReady();
      final current=_view()['students']![id];
      if(current==null)return;
      await _enqueue({'id':newId(),'kind':'deleteStudent',
        'expected':[current],
        'patches':[LocalPatch('students',id,null).toMap()]});
    });
    unawaited(syncNow());
  }

  Future<void> saveRecords(String module,Map<String,LocalRecord> records) async {
    if(module!='attendance' && module!='marks')throw ArgumentError(module);
    if(records.isEmpty)return;
    await _lock(() async{
      _requireReady();
      final view=_view()[module]!;
      final entries=records.entries.toList();
      final operations=<LocalRecord>[];
      // Keep each transaction well below Firestore's 500-write limit.
      for(var i=0;i<entries.length;i+=150){
        final end=(i+150<entries.length)?i+150:entries.length;
        final chunk=entries.sublist(i,end);
        operations.add({'id':newId(),'kind':'records',
          'expected':[for(final e in chunk)view[e.key]],
          'patches':[for(final e in chunk)LocalPatch(module,e.key,e.value).toMap()]});
      }
      await _commit(copyCollections(_base),[..._ops,...operations],{..._loaded});
    });
    unawaited(syncNow());
  }

  Future<void> mutateFees({required String sid,required int month,required int year,
    int? amount,List<String> chosenSubjects=const[],String? paymentId,int? expectedUndoAmount}) async{
    await _lock(() async{
      _requireReady();
      final view=_view();
      final row=view['students']![sid];
      if(row==null)throw StateError('Student no longer exists locally.');
      final id=paymentId??newId();
      if(_ops.any((op)=>op['id']==id))return;
      final ledger=<String,LocalRecord>{
        for(final e in view['fees']!.entries)if(e.value['studentId']==sid)e.key:e.value,
      };
      final patches=feePlan(uid:uid,sid:sid,student:row,records:ledger,month:month,year:year,
          opId:id,amount:amount,chosenSubjects:chosenSubjects,expectedUndoAmount:expectedUndoAmount);
      if(patches.isEmpty)return;
      await _enqueue({'id':id,'kind':'fee',
        'payload':{'studentId':sid,'month':month,'year':year,'amount':amount,
          'subjects':chosenSubjects,'undoAmount':expectedUndoAmount},
        'patches':patches.map((p)=>p.toMap()).toList()});
    });
    unawaited(syncNow());
  }

  Future<void> syncNow() async{
    if(!_owner||_pumping||_ops.isEmpty||blockedMessage!=null)return;
    _pumping=true;
    _changes.add(null);
    try{
      while(_owner && _ops.isNotEmpty && blockedMessage==null){
        final op=Map<String,dynamic>.of(_ops.first);
        final result=await _cloud.apply(op);
        if(result=='retry')break;
        if(result.startsWith('conflict:')){
          await _lock(() async{
            if(!_owner||_ops.isEmpty||_ops.first['id']!=op['id'])return;
            await _commit(copyCollections(_base),[
              {..._ops.first,'blocked':result.substring(9)},..._ops.skip(1),
            ],{..._loaded});
          });
          break;
        }
        if(result!='ok')throw StateError('Unexpected sync response.');
        // Refresh every affected collection before removing the durable outbox item.
        // If a fetch fails after the commit, the operation marker makes retry safe.
        final affected=(op['patches'] as List).map((v)=>(v as Map)['collection'] as String).toSet();
        final fresh=<String,Map<String,LocalRecord>>{};
        for(final name in affected){
          final snap=await _cloud.collection(name).get(const GetOptions(source:Source.server));
          fresh[name]={for(final doc in snap.docs)doc.id:doc.data()};
        }
        await _lock(() async{
          if(!_owner||_ops.isEmpty||_ops.first['id']!=op['id'])return;
          final next=copyCollections(_base)..addAll(fresh);
          await _commit(next,_ops.skip(1).toList(),{..._loaded,...affected});
        });
        _lastError=null;
      }
    }catch(e){
      _lastError='Waiting for sync: $e';
    }finally{
      _pumping=false;
      _changes.add(null);
    }
  }

  Future<void> retryConflict() async{
    await _lock(() async{
      if(!_owner||_ops.isEmpty)return;
      final first=Map<String,dynamic>.of(_ops.first)..remove('blocked');
      await _commit(copyCollections(_base),[first,..._ops.skip(1)],{..._loaded});
    });
    unawaited(syncNow());
  }

  Future<void> discardConflict() async{
    await _lock(() async{
      if(!_owner||blockedMessage==null||_pumping)return;
      await _commit(copyCollections(_base),_ops.skip(1).toList(),{..._loaded});
    });
    unawaited(syncNow());
  }

  static LocalQuery collection(String name)=>LocalQuery(current,name);
  LocalSnapshot _read(String name,List<bool Function(LocalRecord)> filters,int? limit){
    if(!_owner)throw StateError('Account changed.');
    if(!ready)throw StateError('Complete first online sync before reading local data.');
    final rows=_view()[name]??{};
    final list=rows.entries.where((e)=>filters.every((f)=>f(e.value)))
        .map((e)=>LocalDocument(e.key,e.value)).toList();
    return LocalSnapshot(limit==null?list:list.take(limit).toList());
  }
}

/// Small query adapter for the existing screen layout and sorting logic.
class LocalQuery{
  final HiveService store;
  final String name;
  final List<bool Function(LocalRecord)> filters;
  final int? count;
  LocalQuery(this.store,this.name,[this.filters=const[],this.count]);
  static int _compare(dynamic a,dynamic b){
    if(a is Timestamp && b is Timestamp)return a.millisecondsSinceEpoch.compareTo(b.millisecondsSinceEpoch);
    if(a is num && b is num)return a.compareTo(b);
    return a.toString().compareTo(b.toString());
  }
  LocalQuery where(String field,{dynamic isEqualTo,dynamic arrayContains,
    dynamic isGreaterThanOrEqualTo,dynamic isLessThan}){
    return LocalQuery(store,name,[...filters,(row){
      final v=row[field];
      if(isEqualTo!=null && v!=isEqualTo)return false;
      if(arrayContains!=null && (v is! List || !v.contains(arrayContains)))return false;
      if(isGreaterThanOrEqualTo!=null && (v==null||_compare(v,isGreaterThanOrEqualTo)<0))return false;
      if(isLessThan!=null && (v==null||_compare(v,isLessThan)>=0))return false;
      return true;
    }],count);
  }
  LocalQuery limit(int n)=>LocalQuery(store,name,filters,n);
  Future<LocalSnapshot> get() async=>store._read(name,filters,count);
  Stream<LocalSnapshot> snapshots()=>Stream.multi((controller){
    void emit(){try{controller.add(store._read(name,filters,count));}catch(e,s){controller.addError(e,s);}}
    final sub=store.changes.listen((_)=>emit(),onError:controller.addError);
    controller.onCancel=sub.cancel;
    emit();
  });
}
