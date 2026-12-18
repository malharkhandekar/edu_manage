import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../../services/erp_day5_service.dart';

class TimetableScreen extends StatefulWidget {
  final bool owner;
  final List<String> classes,subjects;
  const TimetableScreen({super.key,this.owner=true,this.classes=ErpDay5Service.classes,
    this.subjects=ErpDay5Service.subjects});
  @override
  State<TimetableScreen> createState()=>_TimetableScreenState();
}
class _TimetableScreenState extends State<TimetableScreen> {
  late final _service=ErpDay5Service(FirebaseAuth.instance.currentUser!.uid);
  late String? _className=widget.classes.isEmpty?null:widget.classes.first;
  List<Map<String,dynamic>> _rows=[],_teachers=[];
  bool _busy=false;
  String? _error;
  @override
  void initState(){super.initState();_load();}
  Future<void> _load() async{
    final cls=_className;
    if(_busy||cls==null)return;
    setState((){_busy=true;_error=null;_rows=[];_teachers=[];});
    try{
      final data=await _service.call('eduListTimetable',{'className':cls});
      if(mounted)setState((){_rows=ErpDay5Service.rows(data['rows']);_teachers=ErpDay5Service.rows(data['teachers']);});
    }catch(e){if(mounted)setState(()=>_error=ErpDay5Service.friendly(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _edit([Map<String,dynamic>? slot])async{
    if(_busy||_className==null)return;
    final changed=await Navigator.of(context).push<bool>(MaterialPageRoute(builder:(_)=>_SlotEditor(
      service:_service,owner:widget.owner,cls:_className!,subjects:widget.subjects,teachers:_teachers,slot:slot)));
    if(mounted&&changed==true)await _load();
  }
  Future<void> _delete(Map<String,dynamic> slot)async{
    if(_busy)return;
    final yes=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(title:const Text('Remove weekly class?'),
      content:Text('${slot['subject']} Â· ${slot['day']} ${slot['start']}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Remove'))]));
    if(yes!=true||!mounted||_busy)return;
    setState(()=>_busy=true);
    try{
      await _service.call('eduDeleteTimetable',{'id':slot['id'],'version':slot['version'],'className':_className});
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(ErpDay5Service.friendly(e))));}
    finally{if(mounted){setState(()=>_busy=false);await _load();}}
  }
  @override
  Widget build(BuildContext context)=>Scaffold(
    appBar:AppBar(title:const Text('Weekly timetable'),actions:[IconButton(tooltip:'Refresh',onPressed:_busy?null:_load,icon:const Icon(Icons.refresh))]),
    floatingActionButton:_className!=null&&!_busy&&_error==null?FloatingActionButton.extended(
      onPressed:()=>_edit(),icon:const Icon(Icons.add),label:const Text('Add class')):null,
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:800),
      child:ListView(padding:const EdgeInsets.fromLTRB(18,18,18,100),children:[
        Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(color:const Color(0xFF6C63FF),borderRadius:BorderRadius.circular(20)),
          child:const Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Icon(Icons.calendar_month_rounded,color:Colors.white,size:32),SizedBox(height:12),
            Text('Teaching schedule',style:TextStyle(fontSize:23,fontWeight:FontWeight.bold,color:Colors.white)),
            SizedBox(height:4),Text('Weekly recurring classes Â· local time (IST)',style:TextStyle(color:Colors.white70)),
          ])),
        const SizedBox(height:16),
        DropdownButtonFormField<String>(value:_className,decoration:const InputDecoration(labelText:'Class',border:OutlineInputBorder()),
          items:widget.classes.map((c)=>DropdownMenuItem(value:c,child:Text(c))).toList(),
          onChanged:_busy?null:(v){if(v!=null){setState(()=>_className=v);_load();}}),
        const SizedBox(height:16),
        if(_busy)const LinearProgressIndicator(),
        if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        if(!_busy&&_error==null&&_rows.isEmpty)const Card(child:Padding(padding:EdgeInsets.all(20),child:Text('No scheduled classes. Add the first weekly slot.'))),
        for(final day in ErpDay5Service.days)
          if(_rows.any((r)=>r['day']==day))...[
            Padding(padding:const EdgeInsets.symmetric(vertical:8),child:Text(day,style:Theme.of(context).textTheme.titleLarge)),
            for(final row in _rows.where((r)=>r['day']==day))
              Card(child:ListTile(
                leading:const Icon(Icons.schedule_rounded,color:Color(0xFF6C63FF)),
                title:Text('${row['start']}â€“${row['end']} Â· ${row['subject']}'),
                subtitle:Text([row['teacherName'],row['room']].where((v)=>v!=null&&v.toString().isNotEmpty).join(' Â· ')),
                trailing:row['canEdit']==true?PopupMenuButton<String>(enabled:!_busy,
                  onSelected:(v){if(v=='edit'){_edit(row);}else{_delete(row);}},
                  itemBuilder:(_)=>const [PopupMenuItem(value:'edit',child:Text('Edit')),PopupMenuItem(value:'delete',child:Text('Remove'))]):null,
              )),
          ],
      ]),
    ))),
  );
}
class _SlotEditor extends StatefulWidget{
  final ErpDay5Service service;
  final bool owner;
  final String cls;
  final List<String> subjects;
  final List<Map<String,dynamic>> teachers;
  final Map<String,dynamic>? slot;
  const _SlotEditor({required this.service,required this.owner,required this.cls,required this.subjects,required this.teachers,this.slot});
  @override
  State<_SlotEditor> createState()=>_SlotEditorState();
}
class _SlotEditorState extends State<_SlotEditor>{
  late final String _id=widget.slot?['id']?.toString()??widget.service.newId();
  late String? _subject=widget.slot?['subject']?.toString()??(widget.subjects.isEmpty?null:widget.subjects.first);
  late String _day=widget.slot?['day']?.toString()??'Monday';
  late String _start=widget.slot?['start']?.toString()??'09:00';
  late String _end=widget.slot?['end']?.toString()??'10:00';
  late String? _teacher = widget.owner ? (widget.slot?['teacherUid']?.toString()) : widget.service.uid;
  late final _room=TextEditingController(text:widget.slot?['room']?.toString()??'');
  bool _busy=false;
  String? _error;
  List<Map<String,dynamic>> get _available=>widget.teachers.where((t)=>t['subjects'] is List&&(t['subjects'] as List).contains(_subject)).toList();
  @override
  void dispose(){_room.dispose();super.dispose();}
  Future<void> _pick(bool start)async{
    final current=(start?_start:_end).split(':');
    final t=await showTimePicker(context:context,initialTime:TimeOfDay(hour:int.parse(current[0]),minute:int.parse(current[1])));
    if(t!=null&&mounted)setState((){
      final v='${t.hour.toString().padLeft(2,'0')}:${t.minute.toString().padLeft(2,'0')}';
      if(start){_start=v;}else{_end=v;}
    });
  }
  Future<void> _save()async{
    if(_busy)return;
    if(_subject==null||_start.compareTo(_end)>=0||
      (_teacher!=null&&!_available.any((t)=>t['uid']==_teacher))){
      setState(()=>_error='Choose a valid subject, teacher and time range.');return;
    }
    setState((){_busy=true;_error=null;});
    try{
      await widget.service.call('eduSaveTimetable',{'id':_id,'version':widget.slot?['version'],
        'className':widget.cls,'subject':_subject,'day':_day,'start':_start,'end':_end,'teacherUid':_teacher,'room':_room.text.trim()});
      if(mounted)Navigator.pop(context,true);
    }catch(e){if(mounted)setState(()=>_error=ErpDay5Service.friendly(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context)=>PopScope(canPop:!_busy,child:Scaffold(
    appBar:AppBar(title:Text(widget.slot==null?'Add weekly class':'Edit weekly class')),
    body:SafeArea(child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:560),
      child:ListView(padding:const EdgeInsets.all(20),children:[
        Text(widget.cls,style:Theme.of(context).textTheme.headlineSmall),const SizedBox(height:16),
        DropdownButtonFormField<String>(value:_day,decoration:const InputDecoration(labelText:'Day',border:OutlineInputBorder()),
          items:ErpDay5Service.days.map((d)=>DropdownMenuItem(value:d,child:Text(d))).toList(),onChanged:_busy?null:(v)=>setState(()=>_day=v!)),
        const SizedBox(height:12),
        DropdownButtonFormField<String>(value:widget.subjects.contains(_subject)?_subject:null,decoration:const InputDecoration(labelText:'Subject',border:OutlineInputBorder()),
          items:widget.subjects.map((s)=>DropdownMenuItem(value:s,child:Text(s))).toList(),
          onChanged:_busy?null:(v)=>setState((){_subject=v;_teacher=widget.owner?null:widget.service.uid;})),
        const SizedBox(height:12),
        Row(children:[
          Expanded(child:OutlinedButton.icon(onPressed:_busy?null:()=>_pick(true),icon:const Icon(Icons.access_time),label:Text('Start $_start'))),
          const SizedBox(width:8),
          Expanded(child:OutlinedButton.icon(onPressed:_busy?null:()=>_pick(false),icon:const Icon(Icons.access_time),label:Text('End $_end'))),
        ]),
        const SizedBox(height:12),
        if(widget.owner)DropdownButtonFormField<String>(value:_available.any((t)=>t['uid']==_teacher)?_teacher:'__none',
          isExpanded:true,decoration:const InputDecoration(labelText:'Teacher',border:OutlineInputBorder()),
          items:[const DropdownMenuItem(value:'__none',child:Text('Unassigned / owner')),
            for(final t in _available)DropdownMenuItem(value:t['uid'].toString(),child:Text(t['name'].toString(),overflow:TextOverflow.ellipsis))],
          onChanged:_busy?null:(v)=>setState(()=>_teacher=v=='__none'?null:v)),
        if(!widget.owner)const Text('Assigned to you',style:TextStyle(fontWeight:FontWeight.w600)),
        const SizedBox(height:12),
        TextField(controller:_room,enabled:!_busy,maxLength:80,decoration:const InputDecoration(labelText:'Room (optional)',border:OutlineInputBorder())),
        if(_error!=null)Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
        const SizedBox(height:10),
        FilledButton.icon(onPressed:_busy?null:_save,icon:const Icon(Icons.save_outlined),label:Text(_busy?'Savingâ€¦':'Save schedule')),
      ]),
    ))),
  ));
}
