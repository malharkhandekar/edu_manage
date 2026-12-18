import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'portal_identity.dart';

class AuthService {
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  final GoogleSignIn _googleSignIn = GoogleSignIn();

  // Stream to listen to auth state changes
  Stream<User?> get authStateChanges => _auth.authStateChanges();

  User? get currentUser => _auth.currentUser;

  /// Sign up with email & password, then save extra profile data to Firestore
  Future<Map<String, dynamic>> signUp({
    required String email,
    required String password,
    required String name,
    required String coachingName,
    required String phone,
  }) async {
    if (PortalIdentity.isManagedEmail(email)) {
      return {'success': false, 'message': 'Teacher and student accounts must be created by the coaching owner.'};
    }
    try {
      UserCredential credential = await _auth.createUserWithEmailAndPassword(
        email: email.trim(),
        password: password.trim(),
      );

      final user = credential.user;
      if (user == null) return {'success': false, 'message': 'Signup failed. Try again.'};

      // Update display name in Firebase Auth
      await user.updateDisplayName(name.trim());

      // Save extra data to Firestore
      try {
        await _firestore.collection('users').doc(user.uid).set({
          'uid': user.uid,
          'name': name.trim(),
          'coachingName': coachingName.trim(),
          'phone': phone.trim(),
          'email': email.trim(),
          'createdAt': FieldValue.serverTimestamp(),
          'role': 'admin',
        });
      } catch (e) {
        print('FIRESTORE WRITE ERROR (signup): $e');
        // Account was created in Auth even though Firestore write failed.
        return {
          'success': false,
          'message': 'Account created but profile setup failed. Please contact support.'
        };
      }

      return {'success': true, 'user': user};
    } on FirebaseAuthException catch (e) {
      print('FIREBASE AUTH ERROR (signup): code=${e.code} message=${e.message}');
      return {'success': false, 'message': _authErrorMessage(e.code)};
    } catch (e) {
      print('UNKNOWN ERROR (signup): $e');
      return {'success': false, 'message': 'Something went wrong. Please try again.'};
    }
  }

  /// Login with email & password
  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) async {
    if (PortalIdentity.isManagedEmail(email)) {
      return {'success': false, 'message': 'Choose Teacher or Student and enter your assigned ID.'};
    }
    try {
      UserCredential credential = await _auth.signInWithEmailAndPassword(
        email: email.trim(),
        password: password.trim(),
      );

      final user = credential.user;
      if (user == null) return {'success': false, 'message': 'Login failed. Try again.'};

      return {'success': true, 'user': user};
    } on FirebaseAuthException catch (e) {
      print('FIREBASE AUTH ERROR (login): code=${e.code} message=${e.message}');
      return {'success': false, 'message': _authErrorMessage(e.code)};
    } catch (e) {
      print('UNKNOWN ERROR (login): $e');
      return {'success': false, 'message': 'Something went wrong. Please try again.'};
    }
  }

  /// An assigned ID is a login identifier, not an authorization grant.
  /// The RoleGate verifies the corresponding backend membership separately.
  Future<Map<String, dynamic>> loginManaged({
    required String id,
    required String password,
    required PortalRole role,
  }) async {
    final email = PortalIdentity.emailForId(id, role);
    if (email == null) {
      return {'success': false, 'message': 'Enter your valid assigned ID.'};
    }
    try {
      final credential = await _auth.signInWithEmailAndPassword(
        email: email, password: password,
      );
      if (credential.user == null) {
        return {'success': false, 'message': 'Login failed. Please try again.'};
      }
      return {'success': true, 'user': credential.user};
    } on FirebaseAuthException catch (e) {
      return {'success': false, 'message': _authErrorMessage(e.code)};
    } catch (_) {
      return {'success': false, 'message': 'Unable to sign in. Please try again.'};
    }
  }

  /// Sign in with Google
  Future<Map<String, dynamic>> signInWithGoogle() async {
    try {
      // Trigger the Google Sign-In flow
      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();

      // User cancelled the sign-in
      if (googleUser == null) {
        return {'success': false, 'message': 'Google sign-in was cancelled.'};
      }

      // Obtain the auth details from the request
      final GoogleSignInAuthentication googleAuth = await googleUser.authentication;

      // Create a new credential
      final AuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );

      // Sign in to Firebase with the Google credential
      final UserCredential userCredential = await _auth.signInWithCredential(credential);
      final User? user = userCredential.user;

      if (user == null) return {'success': false, 'message': 'Google sign-in failed. Try again.'};

      // Check if this is a new user — if so, create their Firestore profile
      final isNewUser = userCredential.additionalUserInfo?.isNewUser ?? false;
      if (isNewUser) {
        try {
          await _firestore.collection('users').doc(user.uid).set({
            'uid': user.uid,
            'name': user.displayName ?? '',
            'coachingName': '',
            'phone': user.phoneNumber ?? '',
            'email': user.email ?? '',
            'createdAt': FieldValue.serverTimestamp(),
            'role': 'admin',
            'photoURL': user.photoURL ?? '',
          });
        } catch (e) {
          print('FIRESTORE WRITE ERROR (google signup): $e');
        }
      }

      return {'success': true, 'user': user, 'isNewUser': isNewUser};
    } on FirebaseAuthException catch (e) {
      print('FIREBASE AUTH ERROR (google): code=${e.code} message=${e.message}');
      return {'success': false, 'message': _authErrorMessage(e.code)};
    } catch (e) {
      print('UNKNOWN ERROR (google sign-in): $e');
      return {'success': false, 'message': 'Google sign-in failed. Please try again.'};
    }
  }

  /// Send password reset email
  Future<Map<String, dynamic>> sendPasswordResetEmail(String email) async {
    if (PortalIdentity.isManagedEmail(email)) {
      return {'success': false, 'message': 'Contact your coaching owner to reset your assigned account.'};
    }
    try {
      await _auth.sendPasswordResetEmail(email: email.trim());
      return {'success': true, 'message': 'Password reset email sent.'};
    } on FirebaseAuthException catch (e) {
      print('FIREBASE AUTH ERROR (reset): code=${e.code} message=${e.message}');
      return {'success': false, 'message': _authErrorMessage(e.code)};
    }
  }

  /// Logout
  Future<void> logout() async {
    await _googleSignIn.signOut(); // Also signs out from Google
    await _auth.signOut();
  }

  /// Fetch user profile from Firestore
  Future<Map<String, dynamic>?> getUserProfile(String uid) async {
    try {
      final doc = await _firestore.collection('users').doc(uid).get();
      return doc.data();
    } catch (e) {
      print('FIRESTORE READ ERROR (getUserProfile): $e');
      return null;
    }
  }

  /// Human-readable Firebase error messages
  String _authErrorMessage(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No account found with this email.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
      case 'invalid-credential':
        return 'Invalid email or password.';
      case 'email-already-in-use':
        return 'This email is already registered.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'weak-password':
        return 'Password must be at least 6 characters.';
      case 'user-disabled':
        return 'This account has been disabled.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'network-request-failed':
        return 'Network error. Check your connection.';
      case 'account-exists-with-different-credential':
        return 'An account already exists with a different sign-in method.';
      default:
        return 'Authentication error. Please try again.';
    }
  }
}