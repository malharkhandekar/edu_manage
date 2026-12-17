import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class UserService {
  // Current logged-in user's UID
  static String get uid =>
      FirebaseAuth.instance.currentUser!.uid;

  // Current user's email
  static String get email =>
      FirebaseAuth.instance.currentUser?.email ?? '';

  // Base scoped collection path: users/{uid}/{collectionName}
  static CollectionReference userCollection(String name) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection(name);
  }

  // Check if user is logged in
  static bool get isLoggedIn =>
      FirebaseAuth.instance.currentUser != null;
}