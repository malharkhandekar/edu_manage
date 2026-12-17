import 'package:encrypt/encrypt.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class KeyManager {

  static final storage =
  FlutterSecureStorage();

  static const keyAlias =
      "user_aes_key";

  static Future<Key>
  getOrCreateKey() async {

    String? stored =
    await storage.read(
        key: keyAlias);

    if (stored == null) {

      final key =
      Key.fromSecureRandom(32);

      await storage.write(
        key: keyAlias,
        value: key.base64,
      );

      return key;
    }

    return Key.fromBase64(stored);
  }
}