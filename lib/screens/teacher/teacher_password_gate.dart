import 'package:edu_manage/services/erp_transport.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';

/// The callable also enforces the password gate; hiding the UI is not security.
class TeacherPasswordGate extends StatefulWidget {
  final String uid, loginId;
  const TeacherPasswordGate({super.key, required this.uid, required this.loginId});
  @override
  State<TeacherPasswordGate> createState() => _TeacherPasswordGateState();
}

class _TeacherPasswordGateState extends State<TeacherPasswordGate> {
  final _password = TextEditingController();
  final _confirmation = TextEditingController();
  bool _busy = false, _verified = false, _hidden = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _verify();
  }

  @override
  void dispose() {
    _password.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    if (_busy) return;
    setState(() { _busy = true; _error = null; });
    try {
      await ErpTransport.callable('eduTeacherIdentity').call({});
      if (mounted) setState(() => _verified = true);
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _message(Object e) => e is FirebaseFunctionsException
      ? (e.message ?? 'Verification failed. Sign in again.')
      : 'Check your internet connection and try again.';

  Future<void> _save() async {
    if (_busy || !_verified) return;
    final value = _password.text;
    if (value.length < 15 || value.length > 64 || value.trim() != value ||
        !RegExp(r'[A-Za-z\u0080-\uFFFF]').hasMatch(value) ||
        value != _confirmation.text) {
      setState(() => _error = 'Enter matching passwords of 15–64 characters with letters.');
      return;
    }
    setState(() { _busy = true; _error = null; });
    try {
      if (FirebaseAuth.instance.currentUser?.uid != widget.uid) return;
      await ErpTransport.callable('eduTeacherChangePassword').call({'newPassword': value});
      // Wait past the whole-second session cutoff before enabling a fresh sign-in.
      await Future<void>.delayed(const Duration(seconds: 2));
      if (FirebaseAuth.instance.currentUser?.uid == widget.uid) {
        await FirebaseAuth.instance.signOut();
      }
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Secure your account'), actions: [
      IconButton(tooltip: 'Sign out', onPressed: _busy ? null : () async {
        await FirebaseAuth.instance.signOut();
      }, icon: const Icon(Icons.logout)),
    ]),
    body: SafeArea(child: Center(child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 480), child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(padding: const EdgeInsets.all(24), decoration: BoxDecoration(
            color: const Color(0xFF6C63FF), borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.lock_person_outlined, color: Colors.white, size: 36),
              const SizedBox(height: 14),
              const Text('Teacher account', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.white)),
              Text(widget.loginId, style: const TextStyle(color: Colors.white)),
            ])),
          const SizedBox(height: 20),
          const Text('Set your own password before opening attendance or marks. Choose three unrelated words (15–64 characters). Sign in again after saving.'),
          const SizedBox(height: 16),
          if (_busy) const LinearProgressIndicator(),
          if (_error != null) ...[
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 12),
          ],
          if (!_verified && !_busy) OutlinedButton(onPressed: _verify, child: const Text('Verify account')),
          if (_verified) ...[
            TextField(controller: _password, enabled: !_busy, obscureText: _hidden,
              autocorrect: false, enableSuggestions: false, maxLength: 64,
              decoration: InputDecoration(labelText: 'New password', border: const OutlineInputBorder(),
                suffixIcon: IconButton(onPressed: () => setState(() => _hidden = !_hidden),
                  icon: Icon(_hidden ? Icons.visibility_off : Icons.visibility)))),
            const SizedBox(height: 10),
            TextField(controller: _confirmation, enabled: !_busy, obscureText: _hidden,
              autocorrect: false, enableSuggestions: false, maxLength: 64,
              decoration: const InputDecoration(labelText: 'Confirm password', border: OutlineInputBorder())),
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : _save, child: const Text('Save password and sign in again')),
          ],
        ],
      )),
    ))),
  );
}
