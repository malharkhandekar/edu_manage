import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../services/student_account_service.dart';

/// Read-only student portal. All academic data comes from the authenticated
/// backend; no owner Hive store or unrestricted Firestore collection is opened.
class StudentDashboardScreen extends StatefulWidget {
  final String uid;
  const StudentDashboardScreen({super.key,required this.uid});
  @override
  State<StudentDashboardScreen> createState()=>_StudentDashboardScreenState();
}
class _StudentDashboardScreenState extends State<StudentDashboardScreen> {
  static const _purple=Color(0xFF6C63FF),_green=Color(0xFF059669),
    _amber=Color(0xFFD97706),_red=Color(0xFFDC2626),_blue=Color(0xFF2563EB);
  static const _labels={'home':'Home','attendance':'Attendance','marks':'Marks',
    'fees':'Fees','notices':'Inbox','timetable':'Timetable','profile':'Profile'};
  static const _icons={'home':Icons.home_rounded,'attendance':Icons.fact_check_rounded,
    'marks':Icons.bar_chart_rounded,'fees':Icons.account_balance_wallet_rounded,
    'notices':Icons.notifications_rounded,'timetable':Icons.calendar_month_rounded,'profile':Icons.person_rounded};
  static const _flags={'attendance':'viewAttendance','marks':'viewMarks',
    'fees':'viewFees','notices':'viewNotices','timetable':'viewTimetable'};
  static const _colors={'attendance':_green,'marks':_amber,'fees':_purple,'notices':_blue,'timetable':_purple};
  static const _descriptions={'attendance':'Your recorded classes','marks':'Exam results and scores',
    'fees':'Course balance and payments','notices':'Messages from your institute','timetable':'Weekly class schedule'};
  late final _service=StudentAccountService(widget.uid);
  Map<String,dynamic>? _data;
  String _page='home';
  bool _loading=false;
  String? _error;
  late DateTime _month=DateTime(DateTime.now().year,DateTime.now().month);
  final _scroll=ScrollController();
  bool get _dark=>Theme.of(context).brightness==Brightness.dark;
  Color get _surface=>_dark?const Color(0xFF1C1C2E):Colors.white;
  Color get _ink=>_dark?Colors.white:const Color(0xFF1A1A2E);
  Color get _muted=>_dark?const Color(0xFFB5B5C8):const Color(0xFF697387);
  Color get _border=>_dark?Colors.white.withOpacity(.08):_purple.withOpacity(.09);
  Color _tint(Color c)=>c.withOpacity(_dark ? .20 : .10);
  Map<String,dynamic>? _map(String k){
    final v=_data?[k]; return v is Map?Map<String,dynamic>.from(v):null;
  }
  List<Map<String,dynamic>> _rows(dynamic v)=>v is List
    ?v.whereType<Map>().map((e)=>Map<String,dynamic>.from(e)).toList():[];
  List<String> get _modules=>_flags.keys.where((k)=>_map('permissions')?[_flags[k]]==true).toList();
  List<String> get _nav=>['home',..._modules.where((k)=>k!='notices'&&k!='timetable'),'profile'];
  List<String> get _rail=>['home',..._modules,'profile'];
  String get _monthKey=>DateFormat('yyyy-MM').format(_month);
  String _money(dynamic n)=>'₹${NumberFormat.decimalPattern('en_IN').format(n is num?n:0)}';
  String _percent(dynamic n)=>n is num?'${n.toStringAsFixed(n%1==0?0:1)}%':'—';
  String _text(dynamic v)=>v?.toString()??'';
  bool _limited(String k)=>(_data?['limits'] as List? ??[]).contains(k);
  String _date(dynamic value){
    if(value is! num)return 'Date unavailable';
    return DateFormat('d MMM yyyy').format(DateTime.fromMillisecondsSinceEpoch(value.toInt()));
  }
  String _period(String p){
    if(p=='other')return 'Other recorded payments';
    final date=DateTime.tryParse('$p-01');
    return date==null?p:DateFormat('MMMM yyyy').format(date);
  }

  @override
  void initState(){super.initState();_load();}
  @override
  void dispose(){_scroll.dispose();super.dispose();}
  Future<void> _load() async{
    if(_loading)return;
    setState((){_loading=true;_error=null;_data=null;});
    try{
      final data=await _service.dashboard(_monthKey);
      if(!mounted)return;
      setState((){
        _data=data;
        if(!_rail.contains(_page))_page='home';
      });
    }catch(e){
      if(mounted)setState((){_error=StudentAccountService.friendly(e);_data=null;_page='home';});
    }finally{if(mounted)setState(()=>_loading=false);}
  }
  void _go(String page){
    if(_loading||!_rail.contains(page))return;
    setState(()=>_page=page);
    if(_scroll.hasClients)_scroll.jumpTo(0);
  }
  Future<void> _moveMonth(int offset)async{
    if(_loading)return;
    final next=DateTime(_month.year,_month.month+offset);
    final current=DateTime.now();
    if(next.year<2000||next.isAfter(DateTime(current.year,current.month)))return;
    setState(()=>_month=next);await _load();
  }
  Future<void> _signOut()async{
    try{await FirebaseAuth.instance.signOut();}
    catch(_){if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Unable to sign out. Try again.')));}
  }
  Future<void> _changePassword()async{
    final current=TextEditingController(),next=TextEditingController(),confirm=TextEditingController();
    bool working=false,hide=true;
    String? error;
    try{
      final changed=await showDialog<bool>(context:context,barrierDismissible:false,builder:(ctx)=>StatefulBuilder(
        builder:(dialogCtx,setDialogState)=>PopScope(canPop:!working,child:AlertDialog(
          title:const Text('Change password'),
          content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
            const Text('Use a password of at least 15 characters. Three unrelated words can be easier to remember.'),
            const SizedBox(height:12),
            for(final field in [(current,'Current password'),(next,'New password'),(confirm,'Confirm new password')]) Padding(
              padding:const EdgeInsets.only(bottom:12),
              child:TextField(controller:field.$1,enabled:!working,obscureText:hide,
                enableSuggestions:false,autocorrect:false,
                decoration:InputDecoration(labelText:field.$2,border:const OutlineInputBorder())),
            ),
            TextButton(onPressed:working?null:()=>setDialogState(()=>hide=!hide),child:Text(hide?'Show passwords':'Hide passwords')),
            if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          ])),
          actions:[
            TextButton(onPressed:working?null:()=>Navigator.pop(dialogCtx,false),child:const Text('Cancel')),
            FilledButton(onPressed:working?null:() async{
              final password=next.text;
              if(current.text.isEmpty||password.length<15||password.length>64||password!=confirm.text||password.trim()!=password){
                setDialogState(()=>error='Check your current password, new password length and confirmation.');return;
              }
              setDialogState((){working=true;error=null;});
              try{
                final user=FirebaseAuth.instance.currentUser;
                if(user==null||user.uid!=widget.uid||user.email==null)throw StateError('Account changed.');
                await user.reauthenticateWithCredential(EmailAuthProvider.credential(email:user.email!,password:current.text));
                await user.getIdToken(true);
                await _service.changePassword(password);
      await Future<void>.delayed(const Duration(seconds: 2));
                if(dialogCtx.mounted)Navigator.pop(dialogCtx,true);
              }catch(e){
                if(dialogCtx.mounted)setDialogState((){
                  working=false;error=e is FirebaseAuthException?'Current password verification failed. Sign in again if needed.':StudentAccountService.friendly(e);
                });
              }
            },child:Text(working?'Saving…':'Save')),
          ],
        )),
      ));
      if(changed==true&&FirebaseAuth.instance.currentUser?.uid==widget.uid)await _signOut();
    }finally{current.dispose();next.dispose();confirm.dispose();}
  }

  Widget _box(Widget child,{EdgeInsetsGeometry padding=const EdgeInsets.all(16)})=>Container(
    padding:padding,decoration:BoxDecoration(color:_surface,borderRadius:BorderRadius.circular(18),border:Border.all(color:_border)),child:child);
  Widget _icon(IconData icon,Color color,{double size=44})=>Container(
    width:size,height:size,decoration:BoxDecoration(color:_tint(color),borderRadius:BorderRadius.circular(12)),
    child:Icon(icon,color:color,size:size*.48));
  Widget _section(String text)=>Padding(padding:const EdgeInsets.only(bottom:10),
    child:Text(text,style:TextStyle(color:_ink,fontSize:17,fontWeight:FontWeight.w700)));
  Widget _chip(String text,Color color)=>Container(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
    decoration:BoxDecoration(color:_tint(color),borderRadius:BorderRadius.circular(9)),
    child:Text(text,style:TextStyle(color:color,fontSize:12,fontWeight:FontWeight.w600)));
  Widget _empty(String title,String subtitle,IconData icon)=>_box(Column(children:[
    const SizedBox(height:12),_icon(icon,_purple,size:56),const SizedBox(height:12),
    Text(title,style:TextStyle(color:_ink,fontWeight:FontWeight.w700,fontSize:16),textAlign:TextAlign.center),
    const SizedBox(height:6),Text(subtitle,style:TextStyle(color:_muted,fontSize:13),textAlign:TextAlign.center),
    const SizedBox(height:12),
  ]));
  Widget _limit(String module)=>_empty('History limit reached',
    'This institute’s synced $module history needs pagination or owner review. A partial total is not shown.',Icons.info_outline);
  Widget _title(String page)=>Row(children:[
    _icon(_icons[page]!,_colors[page]??_purple,size:52),const SizedBox(width:12),
    Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text(_labels[page]!,style:TextStyle(fontSize:25,fontWeight:FontWeight.w800,color:_ink)),
      const SizedBox(height:2),Text(_descriptions[page]??'Your student account',style:TextStyle(color:_muted,fontSize:13)),
    ]))
  ]);
  Widget _stat(String value,String label,IconData icon,Color color)=>_box(Column(
    crossAxisAlignment:CrossAxisAlignment.start,children:[
      _icon(icon,color,size:36),const SizedBox(height:10),
      FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
        child:Text(value,style:TextStyle(fontSize:23,fontWeight:FontWeight.w800,color:_ink))),
      const SizedBox(height:4),Text(label,style:TextStyle(color:_muted,fontSize:11,fontWeight:FontWeight.w600)),
    ]));
  Widget _tile(String module)=>Material(color:_surface,borderRadius:BorderRadius.circular(18),
    child:InkWell(borderRadius:BorderRadius.circular(18),onTap:()=>_go(module),
      child:Container(padding:const EdgeInsets.all(15),decoration:BoxDecoration(
        border:Border.all(color:_border),borderRadius:BorderRadius.circular(18)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[_icon(_icons[module]!,_colors[module]!),const Spacer(),Icon(Icons.arrow_forward_rounded,color:_muted,size:18)]),
          const SizedBox(height:13),
          Text(_labels[module]!,style:TextStyle(fontSize:15,fontWeight:FontWeight.w800,color:_ink)),
          const SizedBox(height:4),Text(_descriptions[module]!,style:TextStyle(color:_muted,fontSize:12)),
        ]),
      )));
  Widget _home(){
    final d=_data!,a=_map('attendance'),m=_map('marks'),f=_map('fees');
    final stats=<Widget>[
      if(_modules.contains('attendance')) _stat(_percent(a?['percentage']),'ATTENDANCE',_icons['attendance']!,_green),
      if(_modules.contains('marks')) _stat(_percent(m?['average']),'AVG. SCORE',_icons['marks']!,_amber),
      if(_modules.contains('fees')) _stat(f?['configured']==true?_money(f?['pending']):'—','FEES DUE',_icons['fees']!,_purple),
    ];
    final subjects=(_data?['subjects'] as List? ??[]).whereType<String>();
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      Row(children:[
        _icon(Icons.school_rounded,_purple,size:52),const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text('Welcome back',style:TextStyle(color:_muted,fontSize:13)),
          Text(_text(d['name']),style:TextStyle(color:_ink,fontSize:25,fontWeight:FontWeight.w800),maxLines:2,overflow:TextOverflow.ellipsis),
        ])),
      ]),
      const SizedBox(height:18),
      Container(padding:const EdgeInsets.all(20),decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),
        gradient:const LinearGradient(colors:[_purple,Color(0xFF514ACB)],begin:Alignment.topLeft,end:Alignment.bottomRight)),
        child:Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('STUDENT ACCOUNT',style:TextStyle(color:Colors.white.withOpacity(.76),fontSize:11,fontWeight:FontWeight.w700,letterSpacing:.5)),
            const SizedBox(height:8),
            Text(_text(d['className']),style:const TextStyle(color:Colors.white,fontSize:25,fontWeight:FontWeight.w800)),
            const SizedBox(height:6),
            Text('Roll ${d['roll']}  ·  PRN ${d['prn']}',style:const TextStyle(color:Colors.white)),
            const SizedBox(height:5),
            Text(_text(d['loginId']),style:const TextStyle(color:Colors.white70,fontSize:12)),
          ])),
          const SizedBox(width:12),Icon(Icons.school_rounded,color:Colors.white.withOpacity(.30),size:64),
        ])),
      const SizedBox(height:20),
      if(stats.isNotEmpty) ...[
        LayoutBuilder(builder:(_,c){
          final cols=c.maxWidth>=310?stats.length:1;
          final width=(c.maxWidth-8*(cols-1))/cols;
          return Wrap(spacing:8,runSpacing:8,children:stats.map((w)=>SizedBox(width:width,child:w)).toList());
        }),
        if(_modules.contains('attendance'))Padding(padding:const EdgeInsets.only(top:7),
          child:Text('Attendance: ${DateFormat('MMMM yyyy').format(_month)}',style:TextStyle(color:_muted,fontSize:11))),
        const SizedBox(height:22),
      ],
      if(_modules.isNotEmpty)...[
        _section('Your modules'),
        LayoutBuilder(builder:(_,c){
          final cols=c.maxWidth>=760?3:c.maxWidth>=300?2:1;
          final width=(c.maxWidth-10*(cols-1))/cols;
          return Wrap(spacing:10,runSpacing:10,children:_modules.map((m)=>SizedBox(width:width,child:_tile(m))).toList());
        }),
        const SizedBox(height:22),
      ]else ...[
        _empty('No academic access enabled','Ask your coaching owner to enable access to your records.',Icons.lock_outline),
        const SizedBox(height:18),
      ],
      if(subjects.isNotEmpty)...[
        _section('Enrolled subjects'),
        _box(Wrap(spacing:8,runSpacing:8,children:subjects.map((s)=>_chip(s,_dark?const Color(0xFFA8A1FF):_purple)).toList())),
      ],
    ]);
  }
  Widget _attendance(){
    final a=_map('attendance');
    final current=DateTime.now();
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _title('attendance'),const SizedBox(height:18),
      _box(Row(children:[
        IconButton(tooltip:'Previous month',onPressed:_loading?null:()=>_moveMonth(-1),icon:const Icon(Icons.chevron_left_rounded)),
        Expanded(child:Text(DateFormat('MMMM yyyy').format(_month),textAlign:TextAlign.center,
          style:TextStyle(color:_ink,fontWeight:FontWeight.w700,fontSize:16))),
        IconButton(tooltip:'Next month',onPressed:_loading||!_month.isBefore(DateTime(current.year,current.month))?null:()=>_moveMonth(1),
          icon:const Icon(Icons.chevron_right_rounded)),
      ]),padding:const EdgeInsets.symmetric(horizontal:4,vertical:4)),
      const SizedBox(height:14),
      if(_limited('attendance'))_limit('attendance')
      else if(a==null)_empty('No data available','Refresh or contact your owner.',Icons.fact_check_outlined)
      else ...[
        _box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            Expanded(child:Text('Attendance rate',style:TextStyle(color:_muted,fontWeight:FontWeight.w600))),
            Text(_percent(a['percentage']),style:TextStyle(color:_green,fontSize:24,fontWeight:FontWeight.w800)),
          ]),
          const SizedBox(height:12),
          ClipRRect(borderRadius:BorderRadius.circular(20),child:LinearProgressIndicator(
            value:((a['percentage'] as num? ??0)/100).clamp(0.0,1.0).toDouble(),minHeight:10,
            valueColor:const AlwaysStoppedAnimation(_green),backgroundColor:_tint(_green))),
          const SizedBox(height:17),
          Row(children:[
            for(final k in ['present','absent','leave','total'])Expanded(child:Column(children:[
              Text(_text(a[k]),style:TextStyle(color:k=='present'?_green:k=='absent'?_red:k=='leave'?_amber:_ink,
                fontSize:19,fontWeight:FontWeight.w800)),
              const SizedBox(height:4),
              Text(k=='total'?'Sessions':k[0].toUpperCase()+k.substring(1),style:TextStyle(color:_muted,fontSize:11),textAlign:TextAlign.center),
            ]))
          ]),
          const SizedBox(height:12),
          Text('Attendance is counted per recorded subject session, not per day.',style:TextStyle(color:_muted,fontSize:11)),
        ])),
        const SizedBox(height:20),
        _section('Session history'),
        if(_rows(a['rows']).isEmpty)_empty('No attendance recorded','No synced sessions for this month.',Icons.event_available_outlined),
        for(final r in _rows(a['rows'])) Padding(padding:const EdgeInsets.only(bottom:8),child:_box(Row(children:[
          _icon(r['status']=='Present'?Icons.check_circle_outline:r['status']=='Absent'?Icons.cancel_outlined:Icons.event_busy_outlined,
            r['status']=='Present'?_green:r['status']=='Absent'?_red:_amber,size:40),
          const SizedBox(width:11),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(_text(r['subject']),style:TextStyle(color:_ink,fontWeight:FontWeight.w700)),
            Text('${r['date']} · ${r['className']}',style:TextStyle(color:_muted,fontSize:12)),
          ])),
          _chip(_text(r['status']),r['status']=='Present'?_green:r['status']=='Absent'?_red:_amber),
        ]))),
      ],
    ]);
  }
  Widget _marks(){
    final m=_map('marks');
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _title('marks'),const SizedBox(height:18),
      if(_limited('marks'))_limit('marks')
      else if(m==null)_empty('No results available','Refresh or contact your owner.',Icons.assignment_outlined)
      else ...[
        Row(children:[
          Expanded(child:_stat(_percent(m['average']),'AVERAGE SCORE',Icons.trending_up_rounded,_amber)),
          const SizedBox(width:10),Expanded(child:_stat(_text(m['count']),'RECORDED RESULTS',Icons.assignment_rounded,_purple)),
        ]),
        const SizedBox(height:20),_section('Exam results'),
        if(_rows(m['rows']).isEmpty)_empty('No marks recorded','Your teacher’s synced exam results will appear here.',Icons.assignment_outlined),
        for(final r in _rows(m['rows'])) Padding(padding:const EdgeInsets.only(bottom:10),child:_box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Row(children:[
            _icon(Icons.assignment_outlined,_amber,size:42),const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(_text(r['examName']),style:TextStyle(color:_ink,fontWeight:FontWeight.w800,fontSize:15)),
              Text('${r['subject']} · ${r['className']}',style:TextStyle(color:_muted,fontSize:12)),
              Text(_date(r['dateMs']),style:TextStyle(color:_muted,fontSize:11)),
            ])),
            Column(crossAxisAlignment:CrossAxisAlignment.end,children:[
              Text('${r['marks']}/${r['totalMarks']}',style:TextStyle(color:_ink,fontSize:19,fontWeight:FontWeight.w800)),
              Text(_percent(r['percentage']),style:const TextStyle(color:_green,fontWeight:FontWeight.w700,fontSize:12)),
            ]),
          ]),
          const SizedBox(height:13),ClipRRect(borderRadius:BorderRadius.circular(8),child:LinearProgressIndicator(
            value:((r['percentage'] as num? ??0)/100).clamp(0.0,1.0).toDouble(),minHeight:7,
            valueColor:const AlwaysStoppedAnimation(_purple),backgroundColor:_tint(_purple))),
        ]))),
      ],
    ]);
  }
  Widget _fees(){
    final f=_map('fees');
    final total=f?['total'] as num? ??0,paid=f?['paid'] as num? ??0;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _title('fees'),const SizedBox(height:18),
      if(_limited('fees'))_limit('fees')
      else if(f==null||f['configured']!=true)_empty('No course fees configured','Contact your coaching owner for the fee details.',Icons.receipt_long_outlined)
      else ...[
        Container(padding:const EdgeInsets.all(21),decoration:BoxDecoration(color:_purple,borderRadius:BorderRadius.circular(20)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Text('REMAINING COURSE FEES',style:TextStyle(color:Colors.white70,fontSize:12,fontWeight:FontWeight.w700)),
            const SizedBox(height:8),Text(_money(f['pending']),style:const TextStyle(color:Colors.white,fontSize:34,fontWeight:FontWeight.w800)),
            const SizedBox(height:12),ClipRRect(borderRadius:BorderRadius.circular(10),
              child:LinearProgressIndicator(value:total==0?1.0:(paid/total).clamp(0.0,1.0).toDouble(),minHeight:9,
                valueColor:const AlwaysStoppedAnimation(Colors.white),backgroundColor:Colors.white24)),
            const SizedBox(height:10),
            Text((f['pending'] as num? ??0)<=0?'Course fees fully paid':'Based on synced installment records',
              style:const TextStyle(color:Colors.white,fontSize:13)),
          ])),
        const SizedBox(height:12),
        Row(children:[
          Expanded(child:_stat(_money(total),'TOTAL COURSE FEE',Icons.receipt_long_rounded,_purple)),
          const SizedBox(width:10),Expanded(child:_stat(_money(paid),'RECORDED PAID',Icons.check_circle_rounded,_green)),
        ]),
        const SizedBox(height:20),_section('Payment history'),
        if(_rows(f['payments']).isEmpty)_empty('No payments recorded','Synced installments will appear here.',Icons.receipt_long_outlined),
        for(final r in _rows(f['payments']))Padding(padding:const EdgeInsets.only(bottom:9),child:_box(Row(children:[
          _icon(Icons.receipt_long_rounded,_green,size:42),const SizedBox(width:11),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(_period(_text(r['period'])),style:TextStyle(color:_ink,fontWeight:FontWeight.w700)),
            Text('Recorded installment total',style:TextStyle(color:_muted,fontSize:12)),
          ])),
          Text(_money(r['paidAmount']),style:const TextStyle(color:_green,fontSize:16,fontWeight:FontWeight.w800)),
        ]))),
        const SizedBox(height:12),
        Text('View-only. Contact your coaching owner to pay or correct a receipt.',style:TextStyle(color:_muted,fontSize:12)),
      ],
    ]);
  }
  Widget _timetable(){
    final rows=_rows(_data?['timetable']);
    const days=['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _title('timetable'),const SizedBox(height:12),
      Text('Weekly recurring schedule · IST',style:TextStyle(color:_muted)),const SizedBox(height:12),
      if(_limited('timetable'))_empty('Schedule unavailable','Ask the owner to review the timetable limit.',Icons.info_outline),
      if(rows.isEmpty&&!_limited('timetable'))_empty('No scheduled classes','Your institute has not added a timetable yet.',Icons.calendar_today_outlined),
      for(final day in days)
        if(rows.any((r)=>r['day']==day))...[
          _section(day),
          for(final r in rows.where((r)=>r['day']==day))Padding(padding:const EdgeInsets.only(bottom:10),
            child:_box(Row(children:[
              _icon(Icons.schedule_rounded,_purple,size:42),const SizedBox(width:12),
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(_text(r['subject']),style:TextStyle(color:_ink,fontWeight:FontWeight.w800,fontSize:15)),
                Text('${r['start']} – ${r['end']}',style:TextStyle(color:_muted)),
                if(_text(r['teacherName']).isNotEmpty||_text(r['room']).isNotEmpty)
                  Text([r['teacherName'],r['room']].where((v)=>v!=null&&v.toString().isNotEmpty).join(' · '),style:TextStyle(color:_muted,fontSize:12)),
              ])),
            ]))),
        ],
    ]);
  }
  Widget _notices(){
    final rows=_rows(_data?['notices']);
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _title('notices'),const SizedBox(height:18),
      if(rows.isEmpty)_empty('No messages yet','Messages from your institute and assigned teachers will appear here.',Icons.notifications_none_rounded),
      for(final n in rows)Padding(padding:const EdgeInsets.only(bottom:10),child:_box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          _icon(n['kind']=='feeReminder'?Icons.account_balance_wallet_outlined:Icons.notifications_none_rounded,
            n['kind']=='feeReminder'?_amber:_blue,size:42),const SizedBox(width:11),
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(_text(n['title']),style:TextStyle(color:_ink,fontWeight:FontWeight.w800,fontSize:15)),
            Text([if(_text(n['senderName']).isNotEmpty)_text(n['senderName']),_date(n['createdAt'])].join(' · '),style:TextStyle(color:_muted,fontSize:12)),
          ])),
        ]),
        const SizedBox(height:11),
        Text(_text(n['message']),style:TextStyle(color:_ink,fontSize:14,height:1.4)),
      ]))),
    ]);
  }
  Widget _profile(){
    final d=_data!;
    return Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      _title('profile'),const SizedBox(height:18),
      _box(Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Row(children:[
          CircleAvatar(radius:27,backgroundColor:_tint(_purple),foregroundColor:_purple,child:const Icon(Icons.person_rounded,size:29)),
          const SizedBox(width:12),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(_text(d['name']),style:TextStyle(fontSize:20,fontWeight:FontWeight.w800,color:_ink)),
            Text('Student',style:TextStyle(color:_muted,fontSize:13)),
          ])),
        ]),
        const SizedBox(height:17),
        for(final pair in [('Student ID',d['loginId']),('PRN',d['prn']),('Class',d['className']),('Roll number',d['roll'])])
          Padding(padding:const EdgeInsets.only(bottom:12),child:Row(children:[
            Expanded(flex:2,child:Text(pair.$1,style:TextStyle(color:_muted,fontSize:13))),
            Expanded(flex:3,child:SelectableText(_text(pair.$2),style:TextStyle(color:_ink,fontWeight:FontWeight.w700))),
          ])),
        TextButton.icon(onPressed:()async{await Clipboard.setData(ClipboardData(text:_text(d['loginId'])));
          if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Student ID copied.')));},
          icon:const Icon(Icons.copy_rounded),label:const Text('Copy Student ID')),
      ])),
      const SizedBox(height:18),
      _box(Column(children:[
        ListTile(contentPadding:EdgeInsets.zero,leading:_icon(Icons.password_rounded,_purple,size:38),
          title:const Text('Change password'),trailing:const Icon(Icons.chevron_right_rounded),onTap:_changePassword),
        Divider(color:_border),
        ListTile(contentPadding:EdgeInsets.zero,leading:_icon(Icons.logout_rounded,_red,size:38),
          title:const Text('Sign out'),trailing:const Icon(Icons.chevron_right_rounded),onTap:_signOut),
      ])),
    ]);
  }
  Widget _content(){
    if(_loading)return const Padding(padding:EdgeInsets.all(36),child:Center(child:CircularProgressIndicator()));
    if(_error!=null)return _box(Column(children:[
      Icon(Icons.info_outline,color:_red,size:40),const SizedBox(height:12),
      Text(_error!,textAlign:TextAlign.center),const SizedBox(height:12),
      FilledButton(onPressed:_load,child:const Text('Retry')),
      TextButton(onPressed:_signOut,child:const Text('Sign out')),
    ]));
    if(_data==null)return const SizedBox.shrink();
    switch(_page){
      case 'attendance':return _attendance();
      case 'marks':return _marks();
      case 'fees':return _fees();
      case 'notices':return _notices();
      case 'timetable':return _timetable();
      case 'profile':return _profile();
      default:return _home();
    }
  }
  @override
  Widget build(BuildContext context){
    final wide=MediaQuery.of(context).size.width>=800;
    final nav=_nav,rail=_rail;
    return Scaffold(backgroundColor:_dark?const Color(0xFF0F0F1A):const Color(0xFFF7F7FB),
      appBar:AppBar(backgroundColor:_surface,elevation:0,
        leading:(_page=='notices'||_page=='timetable')&&!wide?IconButton(onPressed:()=>_go('home'),icon:const Icon(Icons.arrow_back_rounded)):null,
        title:Row(children:[
          Container(width:34,height:34,decoration:BoxDecoration(color:_purple,borderRadius:BorderRadius.circular(9)),
            child:const Icon(Icons.school_rounded,color:Colors.white,size:20)),
          const SizedBox(width:9),const Flexible(child:Text('EduManage',overflow:TextOverflow.ellipsis,style:TextStyle(color:_purple,fontSize:19,fontWeight:FontWeight.w800))),
        ]),
        actions:[
          if(_modules.contains('notices'))IconButton(tooltip:'Inbox',onPressed:()=>_go('notices'),icon:const Icon(Icons.notifications_outlined)),
          IconButton(tooltip:'Refresh synced records',onPressed:_loading?null:_load,icon:const Icon(Icons.refresh_rounded)),
          if(_data!=null)IconButton(tooltip:'Profile',onPressed:()=>_go('profile'),icon:const Icon(Icons.account_circle_outlined)),
        ]),
      body:SafeArea(bottom:false,child:Row(children:[
        if(wide)...[
          NavigationRail(backgroundColor:_surface,selectedIndex:rail.contains(_page)?rail.indexOf(_page):0,
            labelType:NavigationRailLabelType.all,onDestinationSelected:_loading?null:(i)=>_go(rail[i]),
            selectedIconTheme:const IconThemeData(color:_purple),selectedLabelTextStyle:const TextStyle(color:_purple,fontWeight:FontWeight.w700),
            destinations:rail.map((p)=>NavigationRailDestination(icon:Icon(_icons[p]),label:Text(_labels[p]!))).toList()),
          VerticalDivider(width:1,thickness:1,color:_border),
        ],
        Expanded(child:RefreshIndicator(onRefresh:_load,child:ListView(controller:_scroll,physics:const AlwaysScrollableScrollPhysics(),
          padding:EdgeInsets.fromLTRB(wide?24:16,20,wide?24:16,24),children:[
            Center(child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:1000),child:SizedBox(width:double.infinity,
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                _content(),
                if(_data!=null)...[
                  const SizedBox(height:20),
                  Text('Synced records · Pull down to refresh',style:TextStyle(color:_muted,fontSize:11)),
                ],
              ])))),
          ]))),
      ])),
      bottomNavigationBar:wide?null:BottomNavigationBar(type:BottomNavigationBarType.fixed,
        backgroundColor:_surface,currentIndex:nav.contains(_page)?nav.indexOf(_page):0,
        selectedItemColor:_purple,unselectedItemColor:_muted,selectedFontSize:11,unselectedFontSize:10.5,
        onTap:_loading?null:(i)=>_go(nav[i]),
        items:nav.map((p)=>BottomNavigationBarItem(icon:Icon(_icons[p]),label:_labels[p]!)).toList()),
    );
  }
}
