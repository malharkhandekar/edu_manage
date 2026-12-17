import 'package:cloud_firestore/cloud_firestore.dart';

import 'encryption_service.dart';

class SecureUserService {

  static final db =
      FirebaseFirestore.instance;

  static Future<void>
  saveStudent(
      Map<String,dynamic> student)
  async {

    final data={

      "name":
      await EncryptionService
          .encryptText(
          student["name"]),

      "fees":
      await EncryptionService
          .encryptText(
          student["fees"]
              .toString())
    };

    await db
        .collection(
        "students")
        .add(data);
  }
}