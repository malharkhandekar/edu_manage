import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../services/erp_day5_service.dart';

class FeeRemindersScreen extends StatefulWidget{
  const FeeRemindersScreen({super.key});
  @override
  State<FeeRemindersScreen> createState()=>_FeeRemindersScreenState();
}
class _FeeRemindersScreenState extends State<FeeRemindersScreen>{
  late final _service=ErpDay5Service(FirebaseAuth.instance.currentUser!.uid);
  bool _busy=false;
  Map<String,dynamic>? _settings;
  String _cls='Class 1';
  String? _error,_progress;
  @override
  void initState(){super.initState();_load();}
  Future<void> _load()async{
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    try{final r=await _service.call('eduFeeReminderSettings',{});if(mounted)setState(()=>_settings=r);}
    catch(e){if(mounted)setState(()=>_error=ErpDay5Service.friendly(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _toggle(bool value)async{
    if(_busy)return;
    setState((){_busy=true;_error=null;});
    try{await _service.call('eduSetFeeReminderSettings',{'enabled':value});}
    catch(e){if(mounted)setState(()=>_error=ErpDay5Service.friendly(e));}
    finally{if(mounted){setState(()=>_busy=false);await _load();}}
  }
  Future<void> _run()async{
    if(_busy||_settings?['enabled']!=true)return;
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Check outstanding balances now?'),content:Text('Eligible students in $_cls will receive a private reminder if there is a balance. At most one automatic reminder per student per week.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Run now'))]));
    if(yes!=true||!mounted||_busy)return;
    setState((){_busy=true;_error=null;_progress='Checking students…';});
    int sent=0,skipped=0,failed=0;
    try{
      final data=await _service.call('eduAnnouncementRoster',{'className':_cls});
      final rows=ErpDay5Service.rows(data['rows']);
      for(var i=0;i<rows.length;i++){
        if(!mounted)return;
        setState(()=>_progress='Checking ${i+1} / ${rows.length}');
        try{
          final r=await _service.call('eduRunFeeReminder',{'studentId':rows[i]['id']});
          if(r['result']=='sent'){sent++;}else{skipped++;}
        }catch(_){failed++;}
      }
      if(mounted)setState(()=>_progress='Sent: $sent · Skipped/already sent: $skipped · Failed: $failed');
    }catch(e){if(mounted)setState(()=>_error=ErpDay5Service.friendly(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(title:const Text('Automatic fee reminders'),actions:[IconButton(onPressed:_busy?null:_load,tooltip:'Refresh',icon:const Icon(Icons.refresh))]),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:640),
      child:ListView(padding:const EdgeInsets.all(20),children:[
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:const Color(0xFF6C63FF),borderRadius:BorderRadius.circular(20)),
          child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Icon(Icons.notifications_active_outlined,color:Colors.white,size:32),SizedBox(height:12),
            Text('Weekly fee reminders',style:TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.bold)),
            Text('Private, based on the synced course balance.',style:TextStyle(color:Colors.white70)),
          ])),
        const SizedBox(height:14),
        if(_busy)const LinearProgressIndicator(),
        if(_settings!=null)...[
          Card(child:SwitchListTile(value:_settings!['enabled']==true,onChanged:_busy?null:_toggle,
            title:const Text('Enable automatic reminders'),subtitle:const Text('For active students with a positive balance and Fees + Inbox access. At most one per week.'))),
          if(_settings!['lastRun'] is num)Card(child:ListTile(title:const Text('Last scheduled run'),
            subtitle:Text(DateTime.fromMillisecondsSinceEpoch((_settings!['lastRun'] as num).toInt()).toLocal().toString()),
            trailing:Text('${_settings!['lastSent']??0} sent'))),
          const SizedBox(height:16),
          Text('Check a class now',style:Theme.of(context).textTheme.titleLarge),
          const SizedBox(height:8),
          DropdownButtonFormField<String>(value:_cls,decoration:const InputDecoration(labelText:'Class',border:OutlineInputBorder()),
            items:ErpDay5Service.classes.map((c)=>DropdownMenuItem(value:c,child:Text(c))).toList(),onChanged:_busy?null:(v)=>setState(()=>_cls=v!)),
          const SizedBox(height:12),
          FilledButton.icon(onPressed:_busy||_settings!['enabled']!=true?null:_run,icon:const Icon(Icons.play_arrow),label:const Text('Run reminders now')),
          if(_progress!=null)Padding(padding:const EdgeInsets.all(10),child:Text(_progress!)),
          const SizedBox(height:8),
          const Text('Scheduled delivery requires deployed backend and Cloud Scheduler. In local testing, use Run reminders now. No external messages or payment collection.'),
        ],
        if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
      ]),
    ))),
  ));
}
