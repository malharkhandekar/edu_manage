import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../services/student_account_service.dart';
import 'student_dashboard_screen.dart';

/// Validate identity and require password change before opening student data.
class StudentAccountGate extends StatefulWidget {
  final String uid,loginId;
  const StudentAccountGate({super.key,required this.uid,required this.loginId});
  @override
  State<StudentAccountGate> createState()=>_StudentAccountGateState();
}
class _StudentAccountGateState extends State<StudentAccountGate> {
  late final StudentAccountService _service=StudentAccountService(widget.uid);
  final _new=TextEditingController(),_confirm=TextEditingController();
  Map<String,dynamic>? _identity;
  String? _error;
  bool _busy=false,_hidden=true;
  static const _purple=Color(0xFF6C63FF);
  @override
  void initState(){super.initState();_load();}
  @override
  void dispose(){_new.dispose();_confirm.dispose();super.dispose();}
  Future<void> _load() async {
    if(_busy)return;
    setState((){_busy=true;_error=null;_identity=null;});
    try{
      final result=await _service.identity();
      if(mounted)setState(()=>_identity=result);
    }catch(e){if(mounted)setState(()=>_error=StudentAccountService.friendly(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  Future<void> _change() async {
    if(_busy)return;
    final value=_new.text;
    if(value.length<15||value.length>64||value.trim()!=value||!RegExp(r'[A-Za-z\u0080-\uFFFF]').hasMatch(value)){
      setState(()=>_error='Use 15–64 characters with letters. Try three unrelated words you can remember.');
      return;
    }
    if(value!=_confirm.text){setState(()=>_error='Passwords do not match.');return;}
    setState((){_busy=true;_error=null;});
    try{
      await _service.changePassword(value);
      await Future<void>.delayed(const Duration(seconds: 2));
      // RoleGate may rebuild on membership update. Still end this exact session
      // and require a fresh login, without affecting a different signed-in user.
      if(FirebaseAuth.instance.currentUser?.uid==widget.uid)await FirebaseAuth.instance.signOut();
    }catch(e){if(mounted)setState(()=>_error=StudentAccountService.friendly(e));}
    finally{if(mounted)setState(()=>_busy=false);}
  }
  @override
  Widget build(BuildContext context){
    final data=_identity,needsChange=data?['mustChangePassword']!=false;
    if(data!=null&&!needsChange) return StudentDashboardScreen(uid:widget.uid);
    return Scaffold(appBar:AppBar(title:const Text('EduManage'),actions:[
      IconButton(tooltip:'Sign out',onPressed:_busy?null:()async{await FirebaseAuth.instance.signOut();},icon:const Icon(Icons.logout_rounded)),
    ]),body:SafeArea(child:Center(child:SingleChildScrollView(padding:const EdgeInsets.all(20),
      child:ConstrainedBox(constraints:const BoxConstraints(maxWidth:480),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Container(padding:const EdgeInsets.all(22),decoration:BoxDecoration(color:_purple,borderRadius:BorderRadius.circular(22)),
          child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            const Icon(Icons.school_rounded,size:36,color:Colors.white),
            const SizedBox(height:15),
            Text(data==null?'Student account':'Hello, ${data['name']}',style:const TextStyle(color:Colors.white,fontSize:23,fontWeight:FontWeight.w800)),
            const SizedBox(height:5),
            Text(widget.loginId,style:const TextStyle(color:Colors.white,fontSize:16)),
            if(data!=null)...[
              const SizedBox(height:5),
              Text('${data['className']} · Roll ${data['roll']} · PRN ${data['prn']}',style:const TextStyle(color:Colors.white70)),
            ]
          ])),
        const SizedBox(height:20),
        if(_busy)const LinearProgressIndicator(),
        if(_error!=null)...[
          const SizedBox(height:12),
          Text(_error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          const SizedBox(height:12),
        ],
        if(data==null&&!_busy)OutlinedButton(onPressed:_load,child:const Text('Verify account again')),
        if(data!=null&&needsChange)...[
          Text('Set your own password',style:Theme.of(context).textTheme.titleLarge),
          const SizedBox(height:8),
          const Text('Your temporary password is for the first sign-in only. Choose at least 15 characters, such as three unrelated words. After saving, sign in with your new password.'),
          const SizedBox(height:16),
          TextField(controller:_new,enabled:!_busy,obscureText:_hidden,maxLength:64,
            enableSuggestions:false,autocorrect:false,
            decoration:InputDecoration(labelText:'New password',border:const OutlineInputBorder(),
              suffixIcon:IconButton(icon:Icon(_hidden?Icons.visibility_off:Icons.visibility),
                onPressed:()=>setState(()=>_hidden=!_hidden)))),
          const SizedBox(height:8),
          TextField(controller:_confirm,enabled:!_busy,obscureText:_hidden,maxLength:64,
            enableSuggestions:false,autocorrect:false,
            decoration:const InputDecoration(labelText:'Confirm new password',border:OutlineInputBorder())),
          const SizedBox(height:12),
          SizedBox(height:48,child:FilledButton.icon(onPressed:_busy?null:_change,
            icon:const Icon(Icons.lock_outline),label:const Text('Save password and sign in again'))),
        ],
      ])),
    ))));
  }
}
