import '../local/hive_service.dart';

/// Student IDs remain stable. The permanent roll is assigned by CloudSync.
class StudentRollService {
  static int? parseRoll(dynamic value)=>parseLocalRoll(value);
  static Future<String> addStudent(Map<String,dynamic> data)=>
      HiveService.current.addStudent(data);
  static Future<void> editStudent({
    required String studentId,
    required Map<String,dynamic> original,
    required String targetClass,
    required int? roll,
    required Map<String,dynamic> changes,
  })=>HiveService.current.editStudent(studentId,original,changes,targetClass,roll);
}
