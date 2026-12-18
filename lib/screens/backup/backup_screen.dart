import 'package:edu_manage/services/erp_transport.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../local/hive_service.dart';
import '../../services/erp_day5_service.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});
  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen> {
  late final String _uid = FirebaseAuth.instance.currentUser!.uid;
  static const _purple = Color(0xFF6C63FF);
  bool _busy = false;
  String? _error, _message, _backupId, _latestId;
  String _className = 'Class 1';
  bool _legacy = false, _searched = false;
  List<Map<String,dynamic>> _versions = [], _students = [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<Map<String,dynamic>> _call(String name, Map<String,dynamic> data) async {
    if (FirebaseAuth.instance.currentUser?.uid != _uid) {
      throw StateError('Account changed.');
    }
    final result = await ErpTransport.callable(
      name, options: HttpsCallableOptions(timeout: const Duration(minutes: 10)),
    ).call(data);
    if (FirebaseAuth.instance.currentUser?.uid != _uid) {
      throw StateError('Account changed.');
    }
    return Map<String,dynamic>.from(result.data as Map);
  }

  void _requireSync() {
    final local = HiveService.current;
    if (!local.ready || local.syncing || local.pendingCount > 0) {
      throw StateError('Wait until this device has finished syncing all changes.');
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!mounted || _busy) return;
    setState(() { _busy=true; _error=null; _message=null; });
    try {
      await action();
    } on StateError catch (e) {
      if (mounted) setState(() => _error = e.message.toString());
    } on FirebaseFunctionsException catch (e) {
      if (mounted) setState(() => _error = e.message ?? 'Request failed. Refresh before retrying.');
    } catch (_) {
      if (mounted) setState(() => _error = 'Could not complete the operation. Check your connection and refresh.');
    } finally {
      if (mounted) setState(() => _busy=false);
    }
  }

  Future<void> _load() async {
    final r = await _call('eduListBackups', {});
    if (!mounted) return;
    setState(() {
      _versions = ErpDay5Service.rows(r['rows']);
      _legacy = r['legacy'] == true;
      _latestId = r['latestId'] as String?;
      if (!_versions.any((v) => v['id']==_backupId && v['status']=='ready')) {
        _backupId = _latestId;
      }
      _students = [];
      _searched = false;
    });
  }

  Future<void> _refresh() => _run(_load);
  Future<bool> _confirm(String title, String message, String action) async =>
    await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: Text(title), content: Text(message), actions:[
        TextButton(onPressed: ()=>Navigator.pop(ctx,false), child:const Text('Cancel')),
        FilledButton(onPressed: ()=>Navigator.pop(ctx,true), child:Text(action)),
      ],
    )) == true;

  Future<void> _create() async {
    if (!await _confirm('Create a cloud backup?',
      'Save a consistent copy of synced students, attendance, fees and marks. Finish syncing all devices first. A failed backup will not replace your last completed version.', 'Create backup')) return;
    await _run(() async {
      _requireSync();
      final r=await _call('eduCreateBackup', {});
      await _load();
      if (mounted) setState(()=>_message='Backup saved: ${r['total']} records.');
    });
  }

  Future<void> _remove(Map<String,dynamic> row) async {
    if (!await _confirm('Remove this backup?', 'Only this backup version will be removed. Live academic data and the latest completed backup stay unchanged.', 'Remove version')) return;
    await _run(() async {
      await _call('eduDeleteBackup', {'backupId':row['id']});
      await _load();
      if (mounted) setState(()=>_message='Backup version removed.');
    });
  }

  Future<void> _find() => _run(() async {
    _requireSync();
    final r=await _call('eduListRecoveryStudents', {'backupId':_backupId,'className':_className});
    if (mounted) setState(() { _students=ErpDay5Service.rows(r['rows']); _searched=true; });
  });

  Future<void> _recover(Map<String,dynamic> row) async {
    if (!await _confirm('Recover ${row['name']}?',
      'Recover this missing student and safe missing history. Existing records will not be overwritten. Any existing fee ledger takes priority. The student login will not be re-enabled automatically. Ensure all devices are synced and no one is editing this student.', 'Recover student')) return;
    await _run(() async {
      _requireSync();
      final r=await _call('eduRecoverStudent', {'backupId':_backupId,'studentId':row['id']});
      if (mounted) setState(() {
        _students.removeWhere((s)=>s['id']==row['id']);
        _message='Recovered ${r['restored']} records. Preserved or skipped ${r['skipped']} existing/overlapping history entries. Review fees and linked login before use.';
      });
    });
  }

  String _date(dynamic value) => value is num
    ? DateTime.fromMillisecondsSinceEpoch(value.toInt()).toLocal().toString().split('.').first
    : 'Unknown time';

  @override
  Widget build(BuildContext context) {
    final ready = _versions.where((r)=>r['status']=='ready').toList();
    final theme=Theme.of(context);
    return PopScope(canPop: !_busy, child: Scaffold(
      appBar: AppBar(title: const Text('Backup & recovery'), actions:[
        IconButton(onPressed:_busy?null:_refresh, icon:const Icon(Icons.refresh), tooltip:'Refresh'),
      ]),
      body: SafeArea(child:Center(child:ConstrainedBox(
        constraints:const BoxConstraints(maxWidth:720),
        child:ListView(padding:const EdgeInsets.all(20),children:[
          Container(
            padding:const EdgeInsets.all(22),
            decoration:BoxDecoration(color:_purple,borderRadius:BorderRadius.circular(22)),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              const Icon(Icons.cloud_done_outlined,size:36,color:Colors.white),
              const SizedBox(height:12),
              Text('Protect your records',style:theme.textTheme.headlineSmall?.copyWith(color:Colors.white,fontWeight:FontWeight.bold)),
              const SizedBox(height:7),
              const Text('Versioned academic backups and safe student recovery.',style:TextStyle(color:Colors.white70)),
            ]),
          ),
          const SizedBox(height:14),
          if(_busy) ...[const LinearProgressIndicator(),const SizedBox(height:8),const Text('Working… keep this screen open.'),const SizedBox(height:10)],
          if(_error!=null) Card(child:Padding(padding:const EdgeInsets.all(12),child:Text(_error!,style:TextStyle(color:theme.colorScheme.error)))),
          if(_message!=null) Card(child:Padding(padding:const EdgeInsets.all(12),child:Text(_message!))),
          FilledButton.icon(onPressed:_busy||_versions.length>=5?null:_create,icon:const Icon(Icons.cloud_upload_outlined),label:const Text('Create backup')),
          const SizedBox(height:10),
          const Text('Up to 5 versions · 5,000 academic records per backup. Synced records only; login accounts, timetables and announcements are not included.'),
          if(_legacy) const Card(child:ListTile(leading:Icon(Icons.info_outline),title:Text('Legacy backup kept'),subtitle:Text('Old-format backups remain untouched. They cannot be restored automatically using this safer recovery method.'))),
          const SizedBox(height:22),
          Text('Backup versions',style:theme.textTheme.titleLarge),
          const SizedBox(height:6),
          if(_versions.isEmpty&&!_busy) const Card(child:ListTile(title:Text('No versions yet'),subtitle:Text('Create your first cloud backup.'))),
          ..._versions.map((r)=> Card(child:ListTile(
            leading:Icon(r['status']=='ready'?Icons.verified_outlined:Icons.pending_outlined),
            title:Text(r['id']==_latestId?'Latest completed backup':_date(r['createdAt'])),
            subtitle:Text('${r['status']} · ${r['total']} records\n${_date(r['createdAt'])}'),
            trailing:r['id']==_latestId?null:IconButton(tooltip:'Remove version',onPressed:_busy?null:()=>_remove(r),icon:const Icon(Icons.delete_outline)),
          ))),
          const SizedBox(height:24),
          Text('Recover a missing student',style:theme.textTheme.titleLarge),
          const SizedBox(height:6),
          const Text('Recovery never deletes or replaces live records. Archived or existing students are not restored. Large histories need manual review.'),
          const SizedBox(height:12),
          DropdownButtonFormField<String>(
            value:ready.any((r)=>r['id']==_backupId)?_backupId:null,
            decoration:const InputDecoration(labelText:'Completed backup',border:OutlineInputBorder()),
            items:ready.map((r)=>DropdownMenuItem<String>(value:r['id'] as String,child:Text(_date(r['createdAt'])))).toList(),
            onChanged:_busy?null:(v)=>setState((){_backupId=v;_searched=false;_students=[];}),
          ),
          const SizedBox(height:12),
          DropdownButtonFormField<String>(
            value:_className,
            decoration:const InputDecoration(labelText:'Class',border:OutlineInputBorder()),
            items:ErpDay5Service.classes.map((c)=>DropdownMenuItem(value:c,child:Text(c))).toList(),
            onChanged:_busy?null:(v)=>setState((){_className=v!;_searched=false;_students=[];}),
          ),
          const SizedBox(height:12),
          OutlinedButton.icon(onPressed:_busy||_backupId==null?null:_find,icon:const Icon(Icons.search),label:const Text('Find missing students')),
          if(_searched&&_students.isEmpty) const Padding(padding:EdgeInsets.all(12),child:Text('No missing active students found in this class.')),
          ..._students.map((r)=>Card(child:ListTile(
            leading:const Icon(Icons.person_outline),title:Text('${r['name']}'),subtitle:Text('Roll ${r['roll']}'),
            trailing:TextButton(onPressed:_busy?null:()=>_recover(r),child:const Text('Recover')),
          ))),
        ]),
      ))),
    ));
  }
}
