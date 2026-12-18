import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../services/erp_day5_service.dart';

class AnnouncementsScreen extends StatefulWidget{
  final List<String> classes;
  const AnnouncementsScreen({super.key,this.classes=ErpDay5Service.classes});
  @override
  State<AnnouncementsScreen> createState()=>_AnnouncementsScreenState();
}
class _AnnouncementsScreenState extends State<AnnouncementsScreen>{
  late final _service=ErpDay5Service(FirebaseAuth.instance.currentUser!.uid);
  late String? _cls=widget.classes.isEmpty?null:widget.classes.first;
  String? _student,_requestId,_error;
  final _title=TextEditingController(),_message=TextEditingController();
  List<Map<String,dynamic>> _rows=[];
  bool _busy=false,_ready=false;
  @override
  void initState(){super.initState();_load();}
  @override
  void dispose(){_title.dispose();_message.dispose();super.dispose();}
  Future<void> _load()async{
    if(_busy||_cls==null)return;
    setState((){_busy=true;_ready=false;_error=null;_rows=[];_student=null;_requestId=null;});
    try{
      final data=await _service.call('eduAnnouncementRoster',{'className':_cls});
      if(mounted)setState((){_rows=ErpDay5Service.rows(data['rows']);_ready=true;});
    }catch(e){if(mounted)setState(()=>_error=ErpDay5Service.friendly(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _send()async{
    if(!_ready||_busy)return;
    if(_title.text.trim().isEmpty||_message.text.trim().isEmpty){setState(()=>_error='Enter a title and message.');return;}
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Send announcement?'),
      content:Text(_student==null?'Everyone in $_cls with inbox access will see this message. Do not include private student details.':'Only the selected student with inbox access will see this message.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Send'))]));
    if(yes!=true||!mounted||_busy)return;
    setState((){_busy=true;_error=null;_requestId??=_service.newId();});
    try{
      await _service.call('eduSendAnnouncement',{'requestId':_requestId,'className':_cls,'studentId':_student,
        'title':_title.text.trim(),'message':_message.text.trim()});
      if(mounted){
        setState((){_title.clear();_message.clear();_requestId=null;});
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Announcement posted to student inbox.')));
      }
    }catch(e){if(mounted)setState(()=>_error=ErpDay5Service.friendly(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(appBar:AppBar(title:const Text('Announcements'),
    actions:[IconButton(onPressed:_busy?null:_load,icon:const Icon(Icons.refresh),tooltip:'Refresh recipients')]),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:640),
      child:ListView(padding:const EdgeInsets.all(20),children:[
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:const Color(0xFF6C63FF),borderRadius:BorderRadius.circular(20)),
          child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Icon(Icons.campaign_outlined,color:Colors.white,size:34),SizedBox(height:10),
            Text('Send a message',style:TextStyle(fontSize:23,color:Colors.white,fontWeight:FontWeight.bold)),
            Text('Class announcements and individual student notices.',style:TextStyle(color:Colors.white70)),
          ])),
        const SizedBox(height:18),
        DropdownButtonFormField<String>(value:_cls,decoration:const InputDecoration(labelText:'Class',border:OutlineInputBorder()),
          items:widget.classes.map((v)=>DropdownMenuItem(value:v,child:Text(v))).toList(),
          onChanged:_busy?null:(v){if(v!=null){setState(()=>_cls=v);_load();}}),
        const SizedBox(height:14),
        if(_busy)const LinearProgressIndicator(),
        if(_ready)...[
          DropdownButtonFormField<String>(value:_student??'__class',isExpanded:true,
            decoration:const InputDecoration(labelText:'Recipient',border:OutlineInputBorder()),
            items:[const DropdownMenuItem(value:'__class',child:Text('Entire class')),
              for(final r in _rows)DropdownMenuItem(value:r['id'].toString(),child:Text('${r['name']} · Roll ${r['roll']}',overflow:TextOverflow.ellipsis))],
            onChanged:_busy?null:(v)=>setState((){_student=v=='__class'?null:v;_requestId=null;})),
          const SizedBox(height:12),
          TextField(controller:_title,enabled:!_busy,maxLength:100,onChanged:(_)=>_requestId=null,
            decoration:const InputDecoration(labelText:'Title',border:OutlineInputBorder())),
          const SizedBox(height:8),
          TextField(controller:_message,enabled:!_busy,maxLength:500,maxLines:5,onChanged:(_)=>_requestId=null,
            decoration:const InputDecoration(labelText:'Message',border:OutlineInputBorder())),
          const Text('In-app inbox only. No SMS, WhatsApp or push notification is sent.'),
          const SizedBox(height:12),
          FilledButton.icon(onPressed:_busy?null:_send,icon:const Icon(Icons.send_rounded),label:Text(_busy?'Sending…':'Send announcement')),
        ],
        if(_error!=null)Padding(padding:const EdgeInsets.only(top:10),child:Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error))),
      ]),
    ))),
  );
}
