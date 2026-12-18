import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../services/student_account_service.dart';

class ManageStudentAccountsScreen extends StatefulWidget {
  const ManageStudentAccountsScreen({super.key});
  @override
  State<ManageStudentAccountsScreen> createState()=>_ManageStudentAccountsScreenState();
}

class _ManageStudentAccountsScreenState extends State<ManageStudentAccountsScreen> {
  static const _purple=Color(0xFF6C63FF);
  late final StudentAccountService _service=StudentAccountService(FirebaseAuth.instance.currentUser!.uid);
  String _className='Class 1';
  String? _code,_error;
  List<Map<String,dynamic>>? _rows;
  final _search=TextEditingController();
  final Set<String> _busy={};
  bool _loading=false;
  String? _bulkProgress;

  @override
  void initState(){super.initState();_load();}
  @override
  void dispose(){_search.dispose();super.dispose();}
  Future<void> _load() async {
    if(_loading)return;
    setState((){_loading=true;_error=null;});
    try{
      final result=await _service.list(_className);
      final list=(result['rows'] as List).map((e)=>Map<String,dynamic>.from(e as Map)).toList();
      list.sort((a,b){
        final ar=int.tryParse(a['roll']?.toString()??'')??2147483647;
        final br=int.tryParse(b['roll']?.toString()??'')??2147483647;
        return ar==br?(a['name']?.toString()??'').compareTo(b['name']?.toString()??''):ar.compareTo(br);
      });
      if(mounted)setState((){_rows=list;_code=result['instituteCode']?.toString();});
    }catch(e){if(mounted)setState((){_rows=null;_error=StudentAccountService.friendly(e);});}
    finally{if(mounted)setState(()=>_loading=false);}
  }

  Future<bool> _confirm(String title,String message) async =>
    await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(title),content:Text(message),actions:[
        TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Confirm')),
      ]))??false;

  String _slip(Map<String,dynamic> data) =>
      'EduManage login\nStudent: ${data['name']??''}\nStudent ID: ${data['loginId']}\nPRN: ${data['prn']}\nTemporary password: ${data['password']}\nExpires in 24 hours. Change at first login. Keep private.';
  Future<void> _share(Map<String,dynamic> data) async {
    final box=context.findRenderObject();
    final origin=box is RenderBox?(box.localToGlobal(Offset.zero) & box.size):null;
    try{
      await Share.share(_slip(data),sharePositionOrigin:origin);
    }catch(_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Sharing not available. Use Copy login details.')));
    }
  }

  Future<void> _repair() async {
    if(_loading||_busy.isNotEmpty)return;
    if(!await _confirm('Check orphaned logins?', 'Disables accounts linked to missing or archived student records. Does not delete marks, attendance, fees or student records.'))return;
    if(!mounted||_busy.isNotEmpty)return;
    setState(()=>_busy.add('__repair'));
    try{
      final result=await _service.repairLogins();
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
        'Repaired: ${result['repaired']}. Remaining: ${result['remaining']}. Failed: ${result['failed']}. Repeat if needed.')));
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(StudentAccountService.friendly(e))));
    }finally{
      if(mounted){setState(()=>_busy.remove('__repair'));await _load();}
    }
  }

  Future<void> _bulk() async {
    if(_busy.isNotEmpty||_loading)return;
    final pending=(_rows??[]).where((r)=>r['status']=='unlinked'||r['status']=='pending').toList();
    if(pending.isEmpty)return;
    if(!await _confirm('Generate ${pending.length} student logins?', 'Creates only unlinked students in $_className. Existing accounts and passwords will not be changed. Keep the result screen open until you share each private slip.'))return;
    if(!mounted||_busy.isNotEmpty)return;
    final slips=<Map<String,dynamic>>[], failures=<String>[];
    setState(()=>_busy.add('__bulk'));
    try{
      for(var i=0;i<pending.length;i++){
        if(!mounted)return;
        final row=pending[i];
        setState(()=>_bulkProgress='Generating ${i+1} of ${pending.length}');
        try{
          final data=await _service.create(row['studentId'] as String);
          if(data['password'] is String)slips.add({...data,'name':row['name']});
          else failures.add('${row['name']}: already linked; use reset if needed.');
        }catch(e){failures.add('${row['name']}: ${StudentAccountService.friendly(e)}');}
      }
      if(!mounted)return;
      await showDialog<void>(context:context,barrierDismissible:false,builder:(ctx)=>PopScope(
        canPop:false,
        child:AlertDialog(title:Text('${slips.length} new student accounts'),
          content:SizedBox(width:520,height:420,child:ListView(children:[
            const Text('Share each slip only with that student or guardian. Passwords will not be saved or shown again.'),
            for(final data in slips)Card(child:Padding(padding:const EdgeInsets.all(12),child:Column(
              crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(data['name']?.toString()??'Student',style:const TextStyle(fontWeight:FontWeight.bold)),
                SelectableText(_slip(data)),
                Wrap(children:[
                  TextButton.icon(onPressed:()async{
                    await Clipboard.setData(ClipboardData(text:_slip(data)));
                    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Individual login copied.')));
                  },icon:const Icon(Icons.copy),label:const Text('Copy')),
                  TextButton.icon(onPressed:()=>_share(data),icon:const Icon(Icons.share),label:const Text('Share')),
                ])
              ]))),
            if(failures.isNotEmpty)...[
              const Text('Accounts to review',style:TextStyle(fontWeight:FontWeight.bold)),
              for(final failure in failures)Text(failure),
            ],
          ])),
          actions:[FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Done — close private slips'))],
        ),
      ));
    }finally{
      slips.clear();
      if(mounted){setState((){_busy.remove('__bulk');_bulkProgress=null;});await _load();}
    }
  }

  Future<void> _credentials(Map<String,dynamic> data) async {
    if(!mounted)return;
    final loginId=data['loginId']?.toString()??'';
    final prn=data['prn']?.toString()??'';
    final password=data['password'] as String?;
    await showDialog<void>(context:context,barrierDismissible:false,builder:(ctx)=>AlertDialog(
      title:Text(password==null?'Student account already linked':'Student login created'),
      content:SingleChildScrollView(child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisSize:MainAxisSize.min,children:[
        const Text('Student ID',style:TextStyle(fontWeight:FontWeight.w700)),
        SelectableText(loginId,style:const TextStyle(fontSize:18,color:_purple,fontWeight:FontWeight.w700)),
        const SizedBox(height:10),
        Text('Permanent PRN: $prn'),
        if(password!=null)...[
          const SizedBox(height:14),
          const Text('Temporary password',style:TextStyle(fontWeight:FontWeight.w700)),
          SelectableText(password,style:const TextStyle(fontSize:18,fontWeight:FontWeight.w700)),
          const SizedBox(height:12),
          const Text('Expires in 24 hours. Password begins with the PRN plus a private random code. The student must set a new password at first login. Share privately with the student or guardian. This password is shown only once.'),
        ]else const Text('No new account created. Use Reset password if the temporary password was lost.'),
      ])),
      actions:[
        TextButton.icon(onPressed:()async{
          await Clipboard.setData(ClipboardData(text:password==null?loginId:
            'Student ID: $loginId\nPRN: $prn\nTemporary password: $password'));
          if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Login details copied. Share privately.')));
        },icon:const Icon(Icons.copy_rounded),label:const Text('Copy login details')),
        if(password!=null)TextButton.icon(onPressed:()=>_share(data),icon:const Icon(Icons.share),label:const Text('Share privately')),
        FilledButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Done')),
      ],
    ));
  }

  Future<void> _action(Map<String,dynamic> row,String action) async {
    final id=row['studentId'] as String;
    if(_busy.isNotEmpty||_loading)return;
    if(action=='reset'&&!await _confirm('Reset student password?',
        'The previous password will stop working. A new temporary password will be shown once.'))return;
    if(action=='archive'&&!await _confirm('Archive student login?', 'Closes the login and keeps all academic and fee history. If you later activate it, reset the password before sharing.'))return;
    if(action=='disable'&&!await _confirm('Disable student login?',
        'The student will not be able to access the portal. Their attendance, fees and marks remain unchanged.'))return;
    if(!mounted||_busy.isNotEmpty||_loading)return;
    setState(()=>_busy.add(id));
    try{
      if(action=='create')await _credentials({...(await _service.create(id)),'name':row['name']});
      else if(action=='reset')await _credentials({...(await _service.reset(id)),'name':row['name']});
      else if(action=='archive')await _service.archive(id);
      else {
        await _service.active(id,action=='activate');
        if(mounted&&action=='activate'&&row['status']=='archived'){
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Account activated. Use Reset password before sharing the login.')));
        }
      }
      if(mounted)await _load();
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(StudentAccountService.friendly(e))));
    }finally{if(mounted)setState(()=>_busy.remove(id));}
  }
  Future<void> _editAccess(Map<String,dynamic> row) async {
    final id=row['studentId'] as String;
    if(_busy.isNotEmpty||_loading)return;
    final raw=row['studentPermissions'];
    final p=<String,bool>{
      for(final k in StudentAccountService.accessFlags) k:raw is Map&&raw[k]==true,
    };
    final labels={'viewAttendance':'Attendance history','viewMarks':'Exam marks',
      'viewFees':'Own course fees','viewNotices':'In-app notices','viewTimetable':'Weekly timetable'};
    setState(()=>_busy.add(id));
    try{
      final save=await showDialog<bool>(context:context,builder:(ctx)=>StatefulBuilder(
        builder:(ctx,setDialogState)=>AlertDialog(
          title:Text('Access — ${row['name']}'),
          content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            const Text('Allow this student to view only their own records.'),
            for(final k in StudentAccountService.accessFlags) SwitchListTile(
              contentPadding:EdgeInsets.zero,title:Text(labels[k]!),value:p[k]!,
              onChanged:(v)=>setDialogState(()=>p[k]=v)),
          ])),
          actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
            FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Save access'))],
        ),
      ));
      if(save==true&&mounted){
        await _service.setPermissions(id,p);
        if(mounted)await _load();
      }
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(StudentAccountService.friendly(e))));
    }finally{if(mounted)setState(()=>_busy.remove(id));}
  }

  Future<void> _notice(Map<String,dynamic> row) async {
    if(_busy.isNotEmpty||_loading)return;
    final id=row['studentId'] as String;
    final requestId=_service.newNoticeId();
    final message=TextEditingController();
    String kind='notice';
    String? error;
    bool sending=false,attempted=false;
    setState(()=>_busy.add(id));
    try{
      final sent=await showDialog<bool>(context:context,barrierDismissible:false,builder:(dialogContext)=>StatefulBuilder(
        builder:(ctx,setDialogState)=>PopScope(
          canPop:!sending,
          child:AlertDialog(
            title:Text('Message to ${row['name']}'),
            content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
              DropdownButtonFormField<String>(value:kind,isExpanded:true,
                items:const [
                  DropdownMenuItem(value:'notice',child:Text('General notice')),
                  DropdownMenuItem(value:'feeReminder',child:Text('Fee reminder')),
                ],
                onChanged:sending||attempted?null:(v)=>setDialogState(()=>kind=v??'notice')),
              const SizedBox(height:12),
              if(kind=='notice')TextField(controller:message,maxLength:500,maxLines:4,
                enabled:!sending&&!attempted,decoration:const InputDecoration(labelText:'Message',border:OutlineInputBorder()))
              else const Text('A reminder uses the current synced fee balance. Enable both Fees and Notices first.'),
              const SizedBox(height:8),
              const Text('Delivered to this student’s in-app inbox only.'),
              if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
            ])),
            actions:[
              TextButton(onPressed:sending?null:()=>Navigator.pop(ctx,false),child:const Text('Close')),
              FilledButton(onPressed:sending?null:() async{
                if(kind=='notice'&&message.text.trim().isEmpty){
                  setDialogState(()=>error='Enter a message.');return;
                }
                setDialogState((){sending=true;attempted=true;error=null;});
                try{
                  await _service.sendNotice(id,requestId,kind,message.text.trim());
                  if(ctx.mounted)Navigator.pop(ctx,true);
                }catch(e){
                  if(ctx.mounted)setDialogState((){sending=false;error=StudentAccountService.friendly(e);});
                }
              },child:Text(sending?'Sending…':attempted?'Retry':'Send')),
            ],
          ),
        ),
      ));
      if(sent==true&&mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Sent to student inbox.')));
    }finally{
      message.dispose();
      if(mounted)setState(()=>_busy.remove(id));
    }
  }
  Widget _card(Map<String,dynamic> row){
    final status=row['status']?.toString()??'unlinked';
    final loginId=row['loginId']?.toString();
    final disabled=_busy.isNotEmpty||_loading;
    final color=status=='active'?const Color(0xFF059669):status=='pending'?const Color(0xFFD97706):Colors.grey;
    return Card(
      margin:const EdgeInsets.only(bottom:12),
      shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(16)),
      child:Padding(padding:const EdgeInsets.all(15),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          CircleAvatar(backgroundColor:_purple.withOpacity(.12),foregroundColor:_purple,
            child:Text(row['roll']?.toString()??'')),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(row['name']?.toString()??'Student',style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700)),
            Text('${row['className']} · Roll ${row['roll']}',style:Theme.of(context).textTheme.bodySmall),
          ])),
          Chip(label:Text(status=='unlinked'?'Not linked':status=='pending'?'Pending':status=='active'?'Active':status.startsWith('archived')?'Archived':'Disabled',
            style:TextStyle(color:color,fontSize:11)),backgroundColor:color.withOpacity(.12)),
        ]),
        if(loginId!=null)...[
          const SizedBox(height:12),
          SelectableText(loginId,style:const TextStyle(color:_purple,fontWeight:FontWeight.w700,fontSize:16)),
          Text('PRN: ${row['prn']}',style:Theme.of(context).textTheme.bodySmall),
          if(row['mustChangePassword']==true)const Text('Password change pending',style:TextStyle(fontSize:12)),
        ],
        const SizedBox(height:10),
        if(_busy.contains(row['studentId']))const LinearProgressIndicator()
        else if(status=='archivedRecord')const Text('Student record archived. Restore it before enabling login.')
        else if(status=='unlinked'||status=='pending')
          SizedBox(width:double.infinity,child:FilledButton.icon(
            icon:const Icon(Icons.person_add_alt_1),label:Text(status=='pending'?'Retry account creation':'Generate login'),
            onPressed:disabled?null:()=>_action(row,'create')))
        else Wrap(spacing:6,children:[
          TextButton.icon(onPressed:disabled?null:()=>_editAccess(row),
            icon:const Icon(Icons.manage_accounts_outlined),label:const Text('Access')),
          if(status=='active') TextButton.icon(onPressed:disabled?null:()=>_notice(row),
            icon:const Icon(Icons.notifications_active_outlined),label:const Text('Send notice')),
          if(status!='archived')TextButton.icon(onPressed:disabled?null:()=>_action(row,'archive'),
            icon:const Icon(Icons.archive_outlined),label:const Text('Archive login')),
          if(status!='archived')TextButton.icon(onPressed:disabled?null:()=>_action(row,'reset'),
            icon:const Icon(Icons.password_rounded),label:const Text('Reset password')),
          TextButton.icon(onPressed:disabled?null:()=>_action(row,status=='active'?'disable':'activate'),
            icon:Icon(status=='active'?Icons.lock_outline:Icons.lock_open_rounded),label:Text(status=='active'?'Disable':'Activate')),
        ]),
      ])),
    );
  }
  @override
  Widget build(BuildContext context){
    final q=_search.text.trim().toLowerCase();
    final visible=(_rows??<Map<String,dynamic>>[]).where((r)=>
      q.isEmpty||'${r['name']} ${r['roll']} ${r['loginId']??''}'.toLowerCase().contains(q)).toList();
    return PopScope(canPop:_busy.isEmpty,child:Scaffold(appBar:AppBar(title:const Text('Student Accounts'),actions:[
      IconButton(onPressed:_loading||_busy.isNotEmpty?null:_load,icon:const Icon(Icons.refresh_rounded),tooltip:'Refresh synced students')
    ]),body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:800),
      child:ListView(padding:const EdgeInsets.all(18),children:[
        Container(padding:const EdgeInsets.all(18),decoration:BoxDecoration(
          gradient:const LinearGradient(colors:[_purple,Color(0xFF514ACB)]),borderRadius:BorderRadius.circular(18)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Icon(Icons.badge_rounded,color:Colors.white,size:30),
            const SizedBox(height:12),
            const Text('Student login IDs',style:TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w800)),
            const SizedBox(height:5),
            Text(_code==null?'Institute code is assigned when you generate the first login.':'Institute code: $_code',
              style:const TextStyle(color:Colors.white)),
            const SizedBox(height:5),
            const Text('Create login access for existing synced students.',style:TextStyle(color:Colors.white70)),
          ])),
        const SizedBox(height:16),
        DropdownButtonFormField<String>(value:_className,isExpanded:true,
          decoration:const InputDecoration(labelText:'Class',border:OutlineInputBorder()),
          items:StudentAccountService.classes.map((c)=>DropdownMenuItem(value:c,child:Text(c))).toList(),
          onChanged:_loading||_busy.isNotEmpty?null:(v){
            if(v==null)return;
            setState((){_className=v;_rows=null;_search.clear();});_load();
          }),
        const SizedBox(height:12),
        TextField(controller:_search,onChanged:(_)=>setState((){}),
          decoration:const InputDecoration(labelText:'Search students',prefixIcon:Icon(Icons.search),border:OutlineInputBorder())),
        const SizedBox(height:16),
        if(_loading)const LinearProgressIndicator(),
        if(_error!=null)Padding(padding:const EdgeInsets.all(12),child:Text(_error!,style:const TextStyle(color:Colors.red))),
        if(_rows!=null)...[
          Text('${_rows!.length} synced students',style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:8),
          if(_bulkProgress!=null)Text(_bulkProgress!),
          FilledButton.icon(onPressed:_loading||_busy.isNotEmpty||!_rows!.any((r)=>r['status']=='unlinked'||r['status']=='pending')?null:_bulk,
            icon:const Icon(Icons.group_add_outlined),label:const Text('Generate all unlinked logins in class')),
          OutlinedButton.icon(onPressed:_loading||_busy.isNotEmpty?null:_repair,
            icon:const Icon(Icons.security),label:const Text('Check orphaned logins')),
          const SizedBox(height:10),
          if(visible.isEmpty)const Padding(padding:EdgeInsets.all(16),child:Text('No students found. Add a student and wait for owner sync.'))
          else ...visible.map(_card),
        ],
      ]),
    )))));
  }
}
