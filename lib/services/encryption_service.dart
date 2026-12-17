import 'package:encrypt/encrypt.dart';

import 'key_manager.dart';

class EncryptionService {

  static Future<String>
  encryptText(String text) async {

    final key =
    await KeyManager
        .getOrCreateKey();

    final iv =
    IV.fromSecureRandom(16);

    final encrypter =
    Encrypter(
        AES(key));

    final encrypted =
    encrypter.encrypt(
        text,
        iv: iv);

    return
      "${iv.base64}:${encrypted.base64}";
  }

  static Future<String>
  decryptText(String text) async {

    final key =
    await KeyManager
        .getOrCreateKey();

    final parts =
    text.split(":");

    final iv =
    IV.fromBase64(
        parts[0]);

    final encrypter =
    Encrypter(
        AES(key));

    return encrypter.decrypt64(
      parts[1],
      iv: iv,
    );
  }
}