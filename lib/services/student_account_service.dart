import 'package:edu_manage/services/erp_transport.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

/// All operations are checked by trusted callable functions.
class StudentAccountService {
  final String uid;
  StudentAccountService(this.uid);
  static const classes = ['Class 1','Class 2','Class 3','Class 4','Class 5',
    'Class 6','Class 7','Class 8','Class 9','Class 10'];

  Future<Map<String,dynamic>> _call(String name, Map<String,dynamic> data) async {
    if(FirebaseAuth.instance.currentUser?.uid!=uid) throw StateError('Account changed.');
    final result=await ErpTransport.callable(name,
      options: HttpsCallableOptions(timeout:const Duration(seconds:70))).call(data);
    if(FirebaseAuth.instance.currentUser?.uid!=uid) throw StateError('Account changed.');
    return Map<String,dynamic>.from(result.data as Map);
  }
  Future<Map<String,dynamic>> list(String className)=>_call('eduListStudentAccounts',{'className':className});
  Future<Map<String,dynamic>> create(String id)=>_call('eduCreateStudentAccount',{'studentId':id});
  Future<Map<String,dynamic>> reset(String id)=>_call('eduResetStudentPassword',{'studentId':id});
  Future<Map<String,dynamic>> repairLogins()=>_call('eduRepairStudentLogins',{});
  Future<void> archive(String id) async {
    await _call('eduArchiveStudentLogin',{'studentId':id});
  }
  Future<void> active(String id,bool active) async {
    await _call('eduSetStudentActive',{'studentId':id,'active':active});
  }
  Future<Map<String,dynamic>> identity()=>_call('eduStudentIdentity',{});
  Future<void> changePassword(String password) async {
    await _call('eduStudentChangePassword',{'newPassword':password});
  }
  static const accessFlags=['viewAttendance','viewMarks','viewFees','viewNotices','viewTimetable'];
  Future<Map<String,dynamic>> dashboard(String month)=>_call('eduStudentDashboard',{'month':month});
  Future<void> setPermissions(String id,Map<String,bool> permissions) async {
    await _call('eduSetStudentPermissions',{'studentId':id,'permissions':permissions});
  }
  String newNoticeId()=>FirebaseFirestore.instance.collection('portal_internal').doc().id;
  Future<void> sendNotice(String id,String requestId,String kind,String? message) async {
    await _call('eduSendStudentNotice',{'studentId':id,'requestId':requestId,'kind':kind,'message':message});
  }
  static String friendly(Object e) {
    if(e is FirebaseFunctionsException) {
      if(['internal','unavailable','not-found'].contains(e.code)) {
        return e.message??'Account service unavailable. Check your connection.';
      }
      return e.message??'Account operation failed.';
    }
    return 'Account operation failed. Please reconnect and try again.';
  }
}
