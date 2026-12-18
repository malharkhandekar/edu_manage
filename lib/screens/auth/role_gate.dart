import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

import '../../services/portal_identity.dart';
import '../dashboard/dashboard_screen.dart';
import '../teacher/teacher_dashboard_screen.dart';
import '../teacher/teacher_password_gate.dart';
import '../student/student_account_gate.dart';

/// Only this gate chooses Owner vs staff/student routes. A selected login tab
/// never authorizes access to an owner or another institute's data.
class RoleGate extends StatelessWidget {
  final User user;
  final Function(bool) onThemeChanged;
  const RoleGate({
    super.key,
    required this.user,
    required this.onThemeChanged,
  });

  @override
  Widget build(BuildContext context) {
    // Existing owner accounts use their own Auth UID and retain offline access.
    // All staff/student accounts MUST use the reserved managed ID namespace.
    if (!PortalIdentity.isManagedEmail(user.email)) {
      if (user.email == null || user.email!.trim().isEmpty) {
        return const _AccessMessage(
          title: 'Account unavailable',
          message: 'Sign in with your registered owner email or assigned ID.',
        );
      }
      return DashboardScreen(key: ValueKey(user.uid), onThemeChanged: onThemeChanged);
    }
    return _ManagedGate(key: ValueKey(user.uid), user: user);
  }
}

class _ManagedGate extends StatefulWidget {
  final User user;
  const _ManagedGate({super.key, required this.user});

  @override
  State<_ManagedGate> createState() => _ManagedGateState();
}

class _ManagedGateState extends State<_ManagedGate> {
  late final Stream<DocumentSnapshot<Map<String, dynamic>>> _membership;

  @override
  void initState() {
    super.initState();
    _membership = FirebaseFirestore.instance
        .collection('portal_access')
        .doc(widget.user.uid)
        .snapshots(includeMetadataChanges: true);
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: _membership,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const _AccessMessage(
            title: 'Account verification failed',
            message: 'Check your internet connection or contact your coaching owner. No owner data was opened.',
          );
        }
        if (!snapshot.hasData) {
          return const _AccessMessage(
            title: 'Verifying account',
            message: 'Connecting to your coaching account...',
            loading: true,
          );
        }
        final doc = snapshot.data!;
        // Do not trust a cached or locally written permission document.
        if (doc.metadata.isFromCache || doc.metadata.hasPendingWrites) {
          return const _AccessMessage(
            title: 'Connect to the internet',
            message: 'Teacher and student access must be verified online.',
            loading: true,
          );
        }
        final access = PortalAccess.parse(
          uid: widget.user.uid,
          email: widget.user.email,
          data: doc.data(),
        );
        if (access == null) {
          return const _AccessMessage(
            title: 'Account not linked or disabled',
            message: 'Ask your coaching owner to activate or verify your account.',
          );
        }
        if (access.role == PortalRole.teacher) {
          final data = doc.data()!;
          if (data['mustChangePassword'] != false || data['credentialChanging'] == true) {
            return TeacherPasswordGate(key: ValueKey(widget.user.uid),
              uid: widget.user.uid, loginId: access.loginId);
          }
          final classes = (data['classes'] is List
              ? (data['classes'] as List).whereType<String>().toList() : <String>[]);
          final subjects = (data['subjects'] is List
              ? (data['subjects'] as List).whereType<String>().toList() : <String>[]);
          final raw = data['permissions'];
          final permissions = <String, bool>{
            for (final key in ['viewStudents', 'manageAttendance', 'manageMarks', 'manageTimetable', 'sendNotifications'])
              key: raw is Map && raw[key] == true,
          };
          return TeacherDashboardScreen(
            key: ValueKey([widget.user.uid, access.ownerUid, ...classes, '|',
              ...subjects, '|', ...permissions.values].join(':')),
            uid: widget.user.uid,
            name: data['name']?.toString() ?? 'Teacher',
            classes: classes, subjects: subjects, permissions: permissions,
          );
        }
        final studentData = doc.data()!;
        final studentPermissions=studentData['studentPermissions'];
        final studentFlags=['viewAttendance','viewMarks','viewFees','viewNotices','viewTimetable']
            .map((k)=>studentPermissions is Map && studentPermissions[k]==true).join(':');
        return StudentAccountGate(
          key: ValueKey('${widget.user.uid}:${studentData['mustChangePassword']}:${studentData['tempExpiresAt']}:$studentFlags'),
          uid: widget.user.uid, loginId: access.loginId,
        );
      },
    );
  }
}

class _AccessMessage extends StatelessWidget {
  final String title;
  final String message;
  final bool loading;
  const _AccessMessage({required this.title, required this.message, this.loading = false});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (loading) const CircularProgressIndicator()
                else Icon(Icons.lock_outline, size: 44, color: Theme.of(context).colorScheme.primary),
                const SizedBox(height: 16),
                Text(title, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center),
                const SizedBox(height: 18),
                OutlinedButton(
                  onPressed: () async { await FirebaseAuth.instance.signOut(); },
                  child: const Text('Sign out'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

