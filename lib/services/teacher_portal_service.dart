import 'package:edu_manage/services/erp_transport.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';

class TeacherPortalService {
  final String uid;
  TeacherPortalService(this.uid);

  Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> data) async {
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Account changed.');
    }
    final result = await ErpTransport.callable(
      name, options: HttpsCallableOptions(timeout: const Duration(seconds: 70)),
    ).call(data);
    if (FirebaseAuth.instance.currentUser?.uid != uid) {
      throw StateError('Account changed.');
    }
    return Map<String, dynamic>.from(result.data as Map);
  }

  Future<List<Map<String, dynamic>>> load(Map<String, dynamic> scope) async {
    final result = await _call('eduTeacherLoad', scope);
    return (result['rows'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
  }

  Future<int> save(Map<String, dynamic> scope, List<Map<String, dynamic>> edits) async {
    final result = await _call('eduTeacherSave', {...scope, 'edits': edits});
    return (result['saved'] as num).toInt();
  }

  static String errorMessage(Object error) {
    if (error is FirebaseFunctionsException) {
      if (error.code == 'internal' || error.code == 'not-found' || error.code == 'unavailable') {
        return 'Service unavailable. Check your connection and Firebase setup.';
      }
      return error.message ?? 'Operation failed (${error.code}).';
    }
    return 'Could not complete the operation. Check your connection and reload.';
  }
}
