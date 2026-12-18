import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../erp/timetable_screen.dart';
import '../erp/announcements_screen.dart';
import 'package:flutter/services.dart';

import '../../services/teacher_portal_service.dart';

/// Separate online-only portal. It never opens the owner's Hive store or data
/// screens. Only sanitized callable results are held in temporary widget state.
class TeacherDashboardScreen extends StatefulWidget {
  final String uid, name;
  final List<String> classes, subjects;
  final Map<String, bool> permissions;
  const TeacherDashboardScreen({super.key, required this.uid, required this.name,
    required this.classes, required this.subjects, required this.permissions});

  @override
  State<TeacherDashboardScreen> createState() => _TeacherDashboardScreenState();
}

class _TeacherDashboardScreenState extends State<TeacherDashboardScreen> {
  static const _labels = {'roster':'Students', 'attendance':'Attendance', 'marks':'Marks'};
  static const _icons = {'home':Icons.home_rounded, 'roster':Icons.people_alt_rounded,
    'attendance':Icons.fact_check_rounded, 'marks':Icons.bar_chart_rounded,
    'profile':Icons.person_rounded};
  static const _descriptions = {'roster':'Class student records', 'attendance':'Daily subject attendance',
    'marks':'Exam scores and results'};
  static const _accent = Color(0xFF6C63FF);
  static const _green = Color(0xFF059669);
  static const _amber = Color(0xFFD97706);
  static const _red = Color(0xFFDC2626);
  static const _colors = {'roster':_accent, 'attendance':_green, 'marks':_amber};
  static const _flags = {'roster':'viewStudents', 'attendance':'manageAttendance', 'marks':'manageMarks'};
  static const _statuses = ['Present', 'Absent', 'Leave'];
  late final TeacherPortalService _service = TeacherPortalService(widget.uid);
  List<String> get _modes => _labels.keys.where((m) => widget.permissions[_flags[m]] == true).toList();
  String? _mode, _className, _subject;
  String _page = 'home';
  List<String> get _pages => ['home', ..._modes, 'profile'];
  final _search = TextEditingController();
  final _scroll = ScrollController();
  DateTime _date = DateTime.now();
  final _exam = TextEditingController();
  final Map<String, TextEditingController> _marks = {}, _totals = {};
  final Map<String, String> _attendance = {};
  List<Map<String,dynamic>>? _rows;
  Map<String,dynamic>? _loadedScope;
  bool _busy = false;
  String? _message;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _className = widget.classes.isEmpty ? null : widget.classes.first;
    _subject = widget.subjects.isEmpty ? null : widget.subjects.first;
    _mode = null;
  }
  @override
  void dispose() {
    _clearRows(disposeImmediately: true);
    _exam.dispose();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }
  void _clearRows({bool disposeImmediately = false}) {
    final controllers = [..._marks.values, ..._totals.values];
    _marks.clear(); _totals.clear(); _attendance.clear();
    _rows = null; _loadedScope = null;
    // TextFields may still be attached until the next rebuild.
    if (disposeImmediately) {
      for (final c in controllers) { c.dispose(); }
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final c in controllers) { c.dispose(); }
      });
    }
  }
  String get _dateString => '${_date.year.toString().padLeft(4, '0')}-${_date.month.toString().padLeft(2, '0')}-${_date.day.toString().padLeft(2, '0')}';
  Map<String,dynamic>? _scope() {
    if (_mode == null || _className == null) return null;
    if (_mode != 'roster' && _subject == null) return null;
    if (_mode == 'marks' && (_exam.text.trim().isEmpty || _exam.text.contains('/'))) return null;
    return {'mode':_mode, 'className':_className,
      if (_mode != 'roster') 'subject':_subject,
      if (_mode == 'attendance') 'date':_dateString,
      if (_mode == 'marks') 'examName':_exam.text.trim()};
  }

  void _change(VoidCallback change) {
    setState(() { _clearRows(); _search.clear(); change(); _message = null; });
  }

  Future<void> _load() async {
    if (_busy) return;
    final scope = _scope();
    if (scope == null) {
      setState(() { _message='Choose a class and subject, and enter an exam name if needed.'; _error=true; });
      return;
    }
    setState(() { _busy=true; _clearRows(); _search.clear(); _message=null; });
    try {
      final rows = await _service.load(scope);
      if (!mounted) return;
      rows.sort((a,b) {
        final rollA=int.tryParse(a['roll']?.toString()??'')??2147483647;
        final rollB=int.tryParse(b['roll']?.toString()??'')??2147483647;
        final order=rollA.compareTo(rollB);
        return order!=0 ? order : (a['name']?.toString()??'').compareTo(b['name']?.toString()??'');
      });
      setState(() {
        _rows=rows; _loadedScope=scope;
        for (final r in rows) {
          final id=r['id'] as String;
          if (_mode == 'attendance' && _statuses.contains(r['status'])) {
            _attendance[id]=r['status'] as String;
          }
          if (_mode == 'marks') {
            _marks[id]=TextEditingController(text:r['marks']?.toString()??'');
            _totals[id]=TextEditingController(text:r['totalMarks']?.toString()??'100');
          }
        }
      });
    } catch(e) {
      if (mounted) setState(() { _message=TeacherPortalService.errorMessage(e); _error=true; });
    } finally { if (mounted) setState(() => _busy=false); }
  }

  Future<void> _save() async {
    if (_busy || _rows == null || _loadedScope == null) return;
    final edits=<Map<String,dynamic>>[];
    for (final r in _rows!) {
      final id=r['id'] as String;
      if (_mode=='attendance') {
        final status=_attendance[id];
        if (status!=null && status!=r['status']) {
          edits.add({'id':id,'version':r['version'],'status':status});
        }
      } else if (_mode=='marks') {
        final entered=_marks[id]!.text.trim();
        if (entered.isEmpty) {
          if (r['marks'] != null) {
            setState(() { _message='Existing marks cannot be cleared. Enter a valid number.'; _error=true; });
            return;
          }
          continue;
        }
        final marks=int.tryParse(entered), total=int.tryParse(_totals[id]!.text.trim());
        if (marks==null || total==null || marks<0 || total<1 || total>100000 || marks>total) {
          setState(() { _message='Check marks and total marks for ${r['name']}.'; _error=true; });
          return;
        }
        if (marks!=r['marks'] || total!=r['totalMarks']) {
          edits.add({'id':id,'version':r['version'],'marks':marks,'totalMarks':total});
        }
      }
    }
    if (edits.isEmpty) {
      setState(() { _error=false; _message='No changed records to save.'; });
      return;
    }
    final scope=Map<String,dynamic>.of(_loadedScope!);
    setState(() { _busy=true; _message=null; });
    try {
      final count=await _service.save(scope,edits);
      if (!mounted) return;
      // A saved batch must be reloaded for new record versions. Do not replay.
      setState(() {
        _clearRows();
        _error=false; _message='Saved $count record(s). Load again to see the latest data.';
      });
    } catch(e) {
      if (mounted) setState(() { _message=TeacherPortalService.errorMessage(e); _error=true; });
    } finally { if (mounted) setState(() => _busy=false); }
  }

  bool get _dark => Theme.of(context).brightness == Brightness.dark;
  Color get _surface => _dark ? const Color(0xFF1C1C2E) : Colors.white;
  Color get _border => _dark ? Colors.white.withOpacity(.08) : _accent.withOpacity(.09);
  Color get _muted => _dark ? const Color(0xFFB5B5C8) : const Color(0xFF697387);
  Color get _ink => _dark ? Colors.white : const Color(0xFF1A1A2E);

  Color _tint(Color color) => color.withOpacity(_dark ? .18 : .10);

  String _label(String page) => page=='home' ? 'Home' : page=='profile' ? 'Profile' : _labels[page]!;
  String get _greeting {
    final hour = DateTime.now().hour;
    return hour < 12 ? 'Good morning' : hour < 17 ? 'Good afternoon' : 'Good evening';
  }

  bool get _hasDraft {
    if (_rows == null) return false;
    for (final r in _rows!) {
      final id = r['id'] as String;
      if (_mode == 'attendance' && _attendance[id] != r['status']) return true;
      if (_mode == 'marks') {
        final marks = _marks[id]?.text.trim() ?? '';
        final total = _totals[id]?.text.trim() ?? '';
        if (marks != (r['marks']?.toString() ?? '') ||
            (marks.isNotEmpty && total != (r['totalMarks']?.toString() ?? '100'))) return true;
      }
    }
    return false;
  }

  Future<bool> _confirmDiscard() async {
    if (!_hasDraft) return true;
    return await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Unsaved changes'),
        content: const Text('Save your attendance or marks before leaving, or discard the unsaved changes.'),
        actions: [
          TextButton(onPressed:()=>Navigator.pop(ctx,false), child:const Text('Keep editing')),
          TextButton(onPressed:()=>Navigator.pop(ctx,true), child:const Text('Discard')),
        ],
      ),
    ) ?? false;
  }
  Future<void> _go(String page) async {
    if (_busy || page == _page || !_pages.contains(page)) return;
    if (!await _confirmDiscard() || !mounted) return;
    _change(() {
      _page=page;
      _mode=_modes.contains(page) ? page : null;
      _exam.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _signOut() async {
    if (_busy || !await _confirmDiscard() || !mounted) return;
    final confirmed = await showDialog<bool>(
      context:context,
      builder:(ctx)=>AlertDialog(
        title:const Text('Sign out?'),
        content:const Text('You can sign in again with your teacher ID and password.'),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Sign out')),
        ],
      ),
    );
    if (confirmed==true && mounted) {
      try {
        await FirebaseAuth.instance.signOut();
      } catch (_) {
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Unable to sign out. Try again.')));
      }
    }
  }

  Future<void> _resetSelection() async {
    if (_busy || !await _confirmDiscard() || !mounted) return;
    _change(() {});
  }

  Widget _box({required Widget child, EdgeInsetsGeometry padding = const EdgeInsets.all(16)}) =>
      Container(
        padding:padding,
        decoration:BoxDecoration(color:_surface,borderRadius:BorderRadius.circular(18),
          border:Border.all(color:_border)),
        child:child,
      );

  Widget _iconBox(IconData icon,Color color,{double size=44}) => Container(
    width:size,height:size,
    decoration:BoxDecoration(color:_tint(color),borderRadius:BorderRadius.circular(12)),
    child:Icon(icon,color:color,size:size*.48),
  );

  Widget _section(String text) => Padding(
    padding:const EdgeInsets.only(bottom:12),
    child:Text(text,style:TextStyle(fontSize:17,fontWeight:FontWeight.w700,color:_ink)),
  );

  Widget _stat(String value,String label,IconData icon,Color color) => _box(
    child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _iconBox(icon,color,size:38),
      const SizedBox(height:13),
      Text(value,style:TextStyle(fontSize:26,fontWeight:FontWeight.w800,color:_ink,height:1.1)),
      const SizedBox(height:5),
      Text(label,style:TextStyle(fontSize:11.5,fontWeight:FontWeight.w600,color:_muted)),
    ]),
  );

  Widget _chip(String label,Color color) => Container(
    padding:const EdgeInsets.symmetric(horizontal:12,vertical:7),
    decoration:BoxDecoration(color:_tint(color),borderRadius:BorderRadius.circular(9)),
    child:Text(label,style:TextStyle(fontSize:12,color:color,fontWeight:FontWeight.w600)),
  );

  Widget _assignments() => _box(child:Column(
    crossAxisAlignment:CrossAxisAlignment.start,
    children:[
      Row(children:[
        _iconBox(Icons.school_rounded,_accent),
        const SizedBox(width:12),
        Expanded(child:Text('Assigned classes',style:TextStyle(color:_ink,fontSize:15,fontWeight:FontWeight.w700))),
      ]),
      const SizedBox(height:13),
      if(widget.classes.isEmpty) Text('No classes assigned',style:TextStyle(color:_muted)),
      Wrap(spacing:7,runSpacing:7,children:widget.classes.map((c)=>_chip(c,_dark?const Color(0xFFA8A1FF):_accent)).toList()),
      const SizedBox(height:19),
      Divider(color:_border),
      const SizedBox(height:10),
      Row(children:[
        _iconBox(Icons.menu_book_rounded,_green,size:38),
        const SizedBox(width:12),
        Expanded(child:Text('Assigned subjects',style:TextStyle(color:_ink,fontSize:15,fontWeight:FontWeight.w700))),
      ]),
      const SizedBox(height:12),
      if(widget.subjects.isEmpty) Text('No subjects assigned',style:TextStyle(color:_muted)),
      Wrap(spacing:7,runSpacing:7,children:widget.subjects.map((s)=>_chip(s,_dark?const Color(0xFF6EE7B7):_green)).toList()),
    ],
  ));

  Widget _moduleTile(String m) => Material(
    color:_surface,
    borderRadius:BorderRadius.circular(18),
    child:InkWell(
      borderRadius:BorderRadius.circular(18),
      onTap:()=>_go(m),
      child:Container(
        padding:const EdgeInsets.all(15),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(18),border:Border.all(color:_border)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            _iconBox(_icons[m]!,_colors[m]!),
            const Spacer(),
            Icon(Icons.arrow_forward_rounded,size:18,color:_muted),
          ]),
          const SizedBox(height:15),
          Text(_labels[m]!,style:TextStyle(fontWeight:FontWeight.w800,fontSize:15,color:_ink)),
          const SizedBox(height:4),
          Text(_descriptions[m]!,style:TextStyle(fontSize:11.5,color:_muted),maxLines:2),
        ]),
      ),
    ),
  );

  Widget _home() {
    final date = MaterialLocalizations.of(context).formatFullDate(DateTime.now());
    final firstAction = _modes.contains('attendance') ? 'attendance' : _modes.contains('roster') ? 'roster' : _modes.isNotEmpty ? _modes.first : null;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        _iconBox(Icons.school_rounded,_accent,size:52),
        const SizedBox(width:13),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(_greeting,style:TextStyle(fontSize:13,color:_muted)),
          Text(widget.name,style:TextStyle(fontSize:24,fontWeight:FontWeight.w800,color:_ink,letterSpacing:-.5),
            maxLines:2,overflow:TextOverflow.ellipsis),
        ])),
        IconButton(tooltip:'Profile',onPressed:()=>_go('profile'),icon:Icon(Icons.account_circle_outlined,color:_accent,size:30)),
      ]),
      const SizedBox(height:9),
      Text(date,style:TextStyle(fontSize:12,color:_muted)),
      const SizedBox(height:20),
      Row(children:[
        Expanded(child:_stat('${widget.classes.length}','CLASSES',Icons.school_rounded,_accent)),
        const SizedBox(width:8),
        Expanded(child:_stat('${widget.subjects.length}','SUBJECTS',Icons.menu_book_rounded,_green)),
        const SizedBox(width:8),
        Expanded(child:_stat('${_modes.length+(widget.permissions['manageTimetable']==true?1:0)+(widget.permissions['sendNotifications']==true?1:0)}','MODULES',Icons.grid_view_rounded,_amber)),
      ]),
      const SizedBox(height:20),
      Container(
        padding:const EdgeInsets.all(20),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),
          gradient:const LinearGradient(colors:[Color(0xFF6C63FF),Color(0xFF514ACB)],
            begin:Alignment.topLeft,end:Alignment.bottomRight)),
        child:Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(firstAction=='attendance'?'TODAY’S ATTENDANCE':'TEACHER PORTAL',
              style:TextStyle(color:Colors.white.withOpacity(.78),fontSize:11,fontWeight:FontWeight.w700,letterSpacing:.5)),
            const SizedBox(height:8),
            Text(firstAction=='attendance'?'Mark attendance':firstAction=='marks'?'Enter marks':
              firstAction=='roster'?'View your students':'Your account is linked',
              style:const TextStyle(color:Colors.white,fontSize:22,fontWeight:FontWeight.w800)),
            if(firstAction==null) ...[
              const SizedBox(height:6),
              Text(widget.permissions['manageTimetable']==true||widget.permissions['sendNotifications']==true
                ?'Open your schedule and communication modules below.':'Ask your owner to enable academic access.',style:const TextStyle(color:Colors.white70,fontSize:13)),
            ] else ...[
              const SizedBox(height:14),
              FilledButton(
                style:FilledButton.styleFrom(backgroundColor:Colors.white,foregroundColor:_accent,
                  shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(22))),
                onPressed:()=>_go(firstAction),
                child:const Text('Start now',style:TextStyle(fontWeight:FontWeight.w700)),
              ),
            ],
          ])),
          const SizedBox(width:8),
          Icon(firstAction==null?Icons.verified_user_outlined:_icons[firstAction],
            color:Colors.white.withOpacity(.30),size:60),
        ]),
      ),
      const SizedBox(height:25),
      if (_modes.isNotEmpty) ...[
        _section('Your modules'),
        LayoutBuilder(builder:(context,c){
          final columns=c.maxWidth>=700?3:c.maxWidth>=320?2:1;
          final width=(c.maxWidth-(columns-1)*10)/columns;
          return Wrap(spacing:10,runSpacing:10,children:[
            for(final m in _modes) SizedBox(width:width,child:_moduleTile(m))
          ]);
        }),
        const SizedBox(height:24),
      ],
      if(widget.permissions['manageTimetable']==true || widget.permissions['sendNotifications']==true)...[
        _section('Schedule & communication'),
        if(widget.permissions['manageTimetable']==true)
          Card(child:ListTile(leading:const Icon(Icons.calendar_month_rounded,color:Color(0xFF6C63FF)),
            title:const Text('Timetable'),subtitle:const Text('View classes and manage your assigned slots'),
            trailing:const Icon(Icons.chevron_right),
            onTap:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>TimetableScreen(
              owner:false,classes:widget.classes,subjects:widget.subjects))))),
        if(widget.permissions['sendNotifications']==true)
          Card(child:ListTile(leading:const Icon(Icons.campaign_outlined,color:Color(0xFF6C63FF)),
            title:const Text('Announcements'),subtitle:const Text('Send messages to assigned classes'),
            trailing:const Icon(Icons.chevron_right),
            onTap:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>AnnouncementsScreen(classes:widget.classes))))),
        const SizedBox(height:20),
      ],
      _section('Your assignments'),
      _assignments(),
      const SizedBox(height:10),
    ]);
  }

  Widget _inputLabel(String s) => Padding(padding:const EdgeInsets.only(bottom:7),
    child:Text(s,style:TextStyle(color:_muted,fontSize:12,fontWeight:FontWeight.w600)));

  InputDecoration _decoration(String label,{IconData? icon}) => InputDecoration(
    labelText:label,
    prefixIcon:icon==null?null:Icon(icon,color:_muted,size:19),
    filled:true,fillColor:_dark?const Color(0xFF141422):const Color(0xFFF8F8FC),
    border:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide(color:_border)),
    enabledBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:BorderSide(color:_border)),
    focusedBorder:OutlineInputBorder(borderRadius:BorderRadius.circular(12),borderSide:const BorderSide(color:_accent)),
    contentPadding:const EdgeInsets.symmetric(horizontal:13,vertical:14),
  );

  Widget _picker(String label,String? value,List<String> values,ValueChanged<String?> onChange,
      {required IconData icon}) => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _inputLabel(label),
    InputDecorator(
      decoration:_decoration('',icon:icon).copyWith(labelText:null),
      child:DropdownButtonHideUnderline(
        child:DropdownButton<String>(
          value:values.contains(value)?value:null,
          hint:Text('Select $label'),
          isExpanded:true,isDense:true,
          items:values.map((v)=>DropdownMenuItem(value:v,child:Text(v,overflow:TextOverflow.ellipsis))).toList(),
          onChanged:_busy||_rows!=null?null:onChange,
          borderRadius:BorderRadius.circular(12),
        ),
      ),
    )
  ]);

  Widget _filters() {
    final locked = _rows != null || _busy;
    final actionColor=_colors[_mode]??_accent;
    final classPicker=_picker('Class',_className,widget.classes,(v)=>_change(()=>_className=v),
      icon:Icons.school_outlined);
    final subjectPicker=_picker('Subject',_subject,widget.subjects,(v)=>_change(()=>_subject=v),
      icon:Icons.menu_book_outlined);
    return _box(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        Icon(Icons.tune_rounded,color:_accent),
        const SizedBox(width:8),
        Expanded(child:Text('Select records',style:TextStyle(fontSize:16,fontWeight:FontWeight.w700,color:_ink))),
        if(_rows!=null)
          TextButton(onPressed:_busy?null:_resetSelection,child:const Text('Change filters')),
      ]),
      const SizedBox(height:13),
      if(_mode=='roster') classPicker else LayoutBuilder(builder:(_,c)=>c.maxWidth>=440
        ? Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Expanded(child:classPicker),const SizedBox(width:12),Expanded(child:subjectPicker)])
        : Column(children:[classPicker,const SizedBox(height:12),subjectPicker])),
      if(_mode=='attendance') ...[
        const SizedBox(height:14),
        _inputLabel('Attendance date'),
        SizedBox(width:double.infinity,child:OutlinedButton.icon(
          style:OutlinedButton.styleFrom(padding:const EdgeInsets.all(13),
            shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12)),
            alignment:Alignment.centerLeft),
          onPressed:locked?null:() async {
            final date=await showDatePicker(context:context,initialDate:_date,
              firstDate:DateTime(2000),lastDate:DateTime(2099,12,31));
            if(date!=null&&mounted) _change(()=>_date=date);
          },
          icon:const Icon(Icons.calendar_today_rounded,size:18),label:Text(_dateString),
        )),
      ],
      if(_mode=='marks') ...[
        const SizedBox(height:14),
        _inputLabel('Exam name'),
        TextField(controller:_exam,enabled:!locked,maxLength:80,
          decoration:_decoration('e.g. Unit Test 1',icon:Icons.assignment_outlined),
          onChanged:(_){if(_message!=null)setState(()=>_message=null);}),
      ],
      const SizedBox(height:14),
      SizedBox(width:double.infinity,height:47,child:FilledButton.icon(
        style:FilledButton.styleFrom(backgroundColor:actionColor,
          shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),
        onPressed:_busy?null:() async {
          if(_rows!=null && !await _confirmDiscard())return;
          if(mounted) await _load();
        },
        icon:Icon(_rows==null?Icons.search_rounded:Icons.refresh_rounded),
        label:Text(_rows==null?'Load students':'Refresh records',style:const TextStyle(fontWeight:FontWeight.w700)),
      )),
    ]));
  }

  Color _statusColor(String status) => status=='Present'
      ? (_dark?const Color(0xFF34D399):_green)
      : status=='Absent'?(_dark?const Color(0xFFF87171):_red)
      : (_dark?const Color(0xFFFBBF24):_amber);
  IconData _statusIcon(String status) => status=='Present'?Icons.check_circle_outline:
      status=='Absent'?Icons.cancel_outlined:Icons.event_busy_outlined;

  Widget _studentRow(Map<String,dynamic> row) {
    final id=row['id'] as String;
    final name=row['name']?.toString()??'';
    final roll=row['roll']?.toString()??'—';
    final initials=name.trim().isEmpty?'?':name.trim()[0].toUpperCase();
    return Padding(
      key:ValueKey(id),
      padding:const EdgeInsets.only(bottom:10),
      child:_box(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          CircleAvatar(radius:22,backgroundColor:_tint(_accent),foregroundColor:_dark?const Color(0xFFA8A1FF):_accent,
            child:Text(initials,style:const TextStyle(fontWeight:FontWeight.w700,fontSize:17))),
          const SizedBox(width:12),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(name,style:TextStyle(fontWeight:FontWeight.w700,fontSize:15,color:_ink)),
            const SizedBox(height:4),
            Text('Roll no. $roll',style:TextStyle(fontSize:12,color:_muted)),
          ])),
          if(_mode=='attendance')
            _chip(_attendance[id]??'Unmarked',
              _attendance[id]==null?_muted:_statusColor(_attendance[id]!)),
        ]),
        if(_mode=='attendance') ...[
          const SizedBox(height:14),
          Wrap(spacing:7,runSpacing:6,children:_statuses.map((status){
            final selected=_attendance[id]==status;
            final color=_statusColor(status);
            return ChoiceChip(
              avatar:Icon(_statusIcon(status),size:16,color:selected?Colors.white:color),
              label:Text(status),selected:selected,
              backgroundColor:_tint(color),selectedColor:status=='Present'?_green:status=='Absent'?_red:_amber,
              labelStyle:TextStyle(color:selected?Colors.white:color,fontWeight:FontWeight.w600,fontSize:12),
              onSelected:_busy?null:(_)=>setState(()=>_attendance[id]=status),
            );
          }).toList()),
        ],
        if(_mode=='marks') ...[
          const SizedBox(height:15),
          Row(children:[
            Expanded(child:TextField(controller:_marks[id],enabled:!_busy,
              keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
              decoration:_decoration('Marks'),onChanged:(_)=>setState((){}))),
            const SizedBox(width:10),
            Expanded(child:TextField(controller:_totals[id],enabled:!_busy,
              keyboardType:TextInputType.number,inputFormatters:[FilteringTextInputFormatter.digitsOnly],
              decoration:_decoration('Out of'),onChanged:(_)=>setState((){}))),
          ]),
        ]
      ])),
    );
  }

  Widget _attendanceSummary() => _box(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    Text('Attendance summary',style:TextStyle(fontSize:14,fontWeight:FontWeight.w700,color:_ink)),
    const SizedBox(height:12),
    Row(children:[
      for(final label in [..._statuses,'Unmarked']) Expanded(child:Column(children:[
        Text('${label=='Unmarked'?(_rows?.length??0)-_attendance.length:_attendance.values.where((v)=>v==label).length}',
          style:TextStyle(fontSize:21,fontWeight:FontWeight.w800,color:label=='Unmarked'?_muted:_statusColor(label))),
        const SizedBox(height:4),
        Text(label,style:TextStyle(fontSize:10.5,color:_muted),textAlign:TextAlign.center),
      ])),
    ]),
  ]));

  Widget _empty(String title,String subtitle,IconData icon) => _box(child:Column(children:[
    const SizedBox(height:14),_iconBox(icon,_accent,size:55),const SizedBox(height:12),
    Text(title,style:TextStyle(color:_ink,fontSize:15,fontWeight:FontWeight.w700),textAlign:TextAlign.center),
    const SizedBox(height:6),Text(subtitle,style:TextStyle(color:_muted,fontSize:12.5),textAlign:TextAlign.center),
    const SizedBox(height:14),
  ]));

  Widget _messageBanner() => Container(
    padding:const EdgeInsets.all(13),
    decoration:BoxDecoration(color:_tint(_error?_red:_green),borderRadius:BorderRadius.circular(12)),
    child:Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Icon(_error?Icons.error_outline:Icons.check_circle_outline,color:_error?_red:_green,size:20),
      const SizedBox(width:9),
      Expanded(child:Text(_message!,style:TextStyle(color:_ink,fontSize:13))),
    ]),
  );

  Widget _module() {
    final mode=_mode!;
    final color=_colors[mode]!;
    final query=_search.text.trim().toLowerCase();
    final filtered=(_rows??<Map<String,dynamic>>[]).where((r)=>
      query.isEmpty||(r['name']?.toString().toLowerCase()??'').contains(query)||
      (r['roll']?.toString()??'').contains(query)).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        _iconBox(_icons[mode]!,color,size:52),const SizedBox(width:13),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(_labels[mode]!,style:TextStyle(color:_ink,fontSize:25,fontWeight:FontWeight.w800)),
          const SizedBox(height:3),Text(_descriptions[mode]!,style:TextStyle(color:_muted,fontSize:12.5)),
        ]))
      ]),
      const SizedBox(height:18),
      _filters(),
      if(_busy) ...[const SizedBox(height:12),const LinearProgressIndicator(minHeight:3)],
      if(_message!=null) ...[const SizedBox(height:12),_messageBanner()],
      const SizedBox(height:18),
      if(_rows==null && !_busy && _message==null)
        _empty('Ready to load','Choose your assigned filters to view students.',Icons.groups_outlined),
      if(_rows!=null) ...[
        if(mode=='attendance' && _rows!.isNotEmpty) ...[_attendanceSummary(),const SizedBox(height:15)],
        Row(children:[
          Expanded(child:Text('${_rows!.length} students',style:TextStyle(color:_ink,fontSize:17,fontWeight:FontWeight.w700))),
          if(mode!='roster' && _hasDraft) _chip('Unsaved changes',_amber),
        ]),
        const SizedBox(height:12),
        if(_rows!.isNotEmpty) ...[
          TextField(controller:_search,decoration:_decoration('Search by name or roll',icon:Icons.search_rounded),
            onChanged:(_)=>setState((){})),
          const SizedBox(height:12),
        ],
        if(_rows!.isEmpty) _empty('No students found','No synced students match this class and subject.',Icons.groups_outlined)
        else if(filtered.isEmpty) _empty('No matching students','Try a different name or roll number.',Icons.search_off_rounded)
        else ...filtered.map(_studentRow),
      ],
    ]);
  }

  Widget _profile() => Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
    _section('My profile'),
    _box(child:Row(children:[
      CircleAvatar(radius:30,backgroundColor:_tint(_accent),foregroundColor:_accent,
        child:const Icon(Icons.person_rounded,size:32)),
      const SizedBox(width:14),
      Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(widget.name,style:TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:_ink)),
        const SizedBox(height:6),
        Text('Teacher account',style:TextStyle(color:_muted,fontSize:13)),
      ])),
    ])),
    const SizedBox(height:18),
    _assignments(),
    const SizedBox(height:18),
    _section('Academic access'),
    _box(child:Column(children:[
      for(final m in _labels.keys) ListTile(
        dense:true,contentPadding:EdgeInsets.zero,
        leading:_iconBox(_icons[m]!,_colors[m]!,size:38),
        title:Text(_labels[m]!,style:TextStyle(fontWeight:FontWeight.w600,color:_ink)),
        trailing:Icon(_modes.contains(m)?Icons.check_circle_outline:Icons.lock_outline,
          color:_modes.contains(m)?_green:_muted),
        subtitle:Text(_modes.contains(m)?'Enabled':'Not enabled',style:TextStyle(color:_muted,fontSize:12)),
      ),
      const SizedBox(height:4),
      Text('Access is managed by your coaching owner.',style:TextStyle(color:_muted,fontSize:12)),
    ])),
    const SizedBox(height:18),
    SizedBox(width:double.infinity,height:48,child:OutlinedButton.icon(
      style:OutlinedButton.styleFrom(foregroundColor:_red,shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),
      onPressed:_busy?null:_signOut,icon:const Icon(Icons.logout_rounded),label:const Text('Sign out'),
    )),
  ]);

  Widget _saveBar() => Container(
    decoration:BoxDecoration(color:_surface,border:Border(top:BorderSide(color:_border))),
    padding:const EdgeInsets.fromLTRB(18,10,18,12),
    child:Center(child:ConstrainedBox(
      constraints:const BoxConstraints(maxWidth:1000),
      child:SizedBox(width:double.infinity,height:46,child:FilledButton.icon(
        style:FilledButton.styleFrom(backgroundColor:_colors[_mode],
          shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(12))),
        onPressed:_busy||!_hasDraft?null:_save,
        icon:_busy?const SizedBox(width:18,height:18,child:CircularProgressIndicator(strokeWidth:2,color:Colors.white))
          :const Icon(Icons.save_outlined),
        label:Text(_busy?'Please wait…':'Save changes',style:const TextStyle(fontWeight:FontWeight.w700)),
      )),
    )),
  );

  @override
  Widget build(BuildContext context) {
    final pages=_pages;
    final selected=pages.indexOf(_page);
    final wide=MediaQuery.of(context).size.width>=800;
    final showSave=_modes.contains(_page)&&_mode!='roster'&&(_rows?.isNotEmpty??false);
    return Scaffold(
      backgroundColor:_dark?const Color(0xFF0F0F1A):const Color(0xFFF7F7FB),
      appBar:AppBar(
        backgroundColor:_surface,elevation:0,
        title:Row(children:[
          Container(width:34,height:34,decoration:BoxDecoration(color:_accent,borderRadius:BorderRadius.circular(9)),
            child:const Icon(Icons.school_rounded,color:Colors.white,size:20)),
          const SizedBox(width:10),
          const Text('EduManage',style:TextStyle(color:_accent,fontSize:19,fontWeight:FontWeight.w800)),
        ]),
        actions:[
          Padding(padding:const EdgeInsets.only(right:12),child:Center(
            child:_chip('Teacher',_dark?const Color(0xFFA8A1FF):_accent),
          )),
        ],
      ),
      body:SafeArea(bottom:false,child:Row(children:[
        if(wide) ...[
          NavigationRail(
            backgroundColor:_surface,
            selectedIndex:selected<0?0:selected,
            onDestinationSelected:_busy?null:(index)=>_go(pages[index]),
            labelType:NavigationRailLabelType.all,
            selectedIconTheme:const IconThemeData(color:_accent),
            selectedLabelTextStyle:const TextStyle(color:_accent,fontWeight:FontWeight.w700),
            unselectedLabelTextStyle:TextStyle(color:_muted),
            destinations:pages.map((p)=>NavigationRailDestination(icon:Icon(_icons[p]),label:Text(_label(p)))).toList(),
          ),
          VerticalDivider(width:1,thickness:1,color:_border),
        ],
        Expanded(child:Column(children:[
          Expanded(child:SingleChildScrollView(
            controller:_scroll,
            padding:EdgeInsets.fromLTRB(wide?28:16,20,wide?28:16,24),
            child:Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1000),
              child:SizedBox(width:double.infinity,
                child:_page=='home'?_home():_page=='profile'?_profile():_module())),
            ),
          )),
          if(showSave) _saveBar(),
        ])),
      ])),
      bottomNavigationBar:wide?null:BottomNavigationBar(
        type:BottomNavigationBarType.fixed,
        currentIndex:selected<0?0:selected,
        onTap:_busy?null:(i)=>_go(pages[i]),
        backgroundColor:_surface,
        selectedItemColor:_accent,unselectedItemColor:_muted,
        selectedFontSize:11,unselectedFontSize:10.5,
        items:pages.map((p)=>BottomNavigationBarItem(icon:Icon(_icons[p]),label:_label(p))).toList(),
      ),
    );
  }
}
