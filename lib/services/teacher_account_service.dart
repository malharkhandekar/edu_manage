import 'package:edu_manage/services/erp_transport.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

class TeacherAccountService {
  static const classes = [
    'Class 1','Class 2','Class 3','Class 4','Class 5',
    'Class 6','Class 7','Class 8','Class 9','Class 10',
  ];
  static const subjects = ['English','Math','Science','Computer','Sanskrit'];

  final String ownerUid;
  TeacherAccountService(this.ownerUid);

  void _checkAccount() {
    if (FirebaseAuth.instance.currentUser?.uid != ownerUid) {
      throw StateError('Account changed. Sign in as the owner again.');
    }
  }

  CollectionReference<Map<String, dynamic>> get _teachers =>
      FirebaseFirestore.instance.collection('users').doc(ownerUid).collection('teachers');

  Stream<QuerySnapshot<Map<String, dynamic>>> watch() {
    _checkAccount();
    return _teachers.snapshots(includeMetadataChanges: true);
  }

  // A Firestore auto ID is generated locally without writing to the database.
  String newRequestId() => _teachers.doc().id;

  Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> data) async {
    _checkAccount();
    final result = await ErpTransport.callable(
      name, options: HttpsCallableOptions(timeout: const Duration(seconds: 70)),
    ).call(data);
    _checkAccount();
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<Map<String, dynamic>> create({
    required String requestId,
    required String name,
    required List<String> classes,
    required List<String> subjects,
  }) => _call('eduCreateTeacher', {
    'requestId': requestId, 'name': name,
    'classes': classes, 'subjects': subjects,
  });

  Future<void> setActive(String uid, bool active) async {
    await _call('eduSetTeacherActive', {'uid': uid, 'active': active});
  }

  Future<Map<String, dynamic>> resetPassword(String uid) =>
      _call('eduResetTeacherPassword', {'uid': uid});

  Future<void> setPermissions({
    required String uid,
    required List<String> classes,
    required List<String> subjects,
    required Map<String, bool> permissions,
  }) async {
    await _call('eduSetTeacherPermissions', {
      'uid': uid, 'classes': classes, 'subjects': subjects,
      'permissions': permissions,
    });
  }

  static String friendlyError(Object error) {
    if (error is FirebaseFunctionsException) {
      if (error.code == 'not-found' || error.code == 'unavailable') {
        return 'Account service is unavailable. Check internet and Firebase Functions setup.';
      }
      return error.message ?? 'Account operation failed (${error.code}).';
    }
    return 'Account operation failed. Check the connection and try again.';
  }
}
