import 'package:hive/hive.dart';

class HiveService {

  static final studentBox =
  Hive.box("students");

  static Future<void> saveStudent(
      String id,
      Map<String,dynamic> data)
  async {

    await studentBox.put(
      id,
      data,
    );
  }
}