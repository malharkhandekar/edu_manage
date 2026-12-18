import 'package:edu_manage/services/erp_transport.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

class ErpDay5Service {
  ErpDay5Service(this.uid);
  final String uid;
  static const classes = ['Class 1','Class 2','Class 3','Class 4','Class 5',
    'Class 6','Class 7','Class 8','Class 9','Class 10'];
  static const subjects = ['English','Math','Science','Computer','Sanskrit'];
  static const days = ['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
  String newId() => FirebaseFirestore.instance.collection('portal_internal').doc().id;
  Future<Map<String,dynamic>> call(String name, Map<String,dynamic> data) async {
    if(FirebaseAuth.instance.currentUser?.uid!=uid) throw StateError('Account changed.');
    final r=await ErpTransport.callable(name,options: HttpsCallableOptions(timeout:const Duration(seconds:70))).call(data);
    if(FirebaseAuth.instance.currentUser?.uid!=uid) throw StateError('Account changed.');
    return Map<String,dynamic>.from(r.data as Map);
  }
  static List<Map<String,dynamic>> rows(dynamic value)=>value is List?
    value.whereType<Map>().map((m)=>Map<String,dynamic>.from(m)).toList():[];
  static String friendly(Object e)=>e is FirebaseFunctionsException?
    (e.message??'Request failed. Please refresh and try again.'):'Check your connection and sign in again if needed.';
}
