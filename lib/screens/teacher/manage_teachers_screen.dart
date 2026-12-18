import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/teacher_account_service.dart';

class ManageTeachersScreen extends StatefulWidget {
  const ManageTeachersScreen({super.key});

  @override
  State<ManageTeachersScreen> createState() => _ManageTeachersScreenState();
}

class _ManageTeachersScreenState extends State<ManageTeachersScreen> {
  late final TeacherAccountService _service;
  late final Stream<QuerySnapshot<Map<String, dynamic>>> _teachers;
  final Set<String> _busy = {};
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    _service = TeacherAccountService(FirebaseAuth.instance.currentUser!.uid);
    _teachers = _service.watch();
  }

  void _message(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? Colors.red.shade700 : const Color(0xFF059669),
    ));
  }

  Future<void> _addTeacher() async {
    if (_creating) return;
    setState(() => _creating = true);
    try {
      final result = await Navigator.of(context).push<Map<String, dynamic>>(
        MaterialPageRoute(builder: (_) => _AddTeacherScreen(service: _service)),
      );
      if (mounted && result != null) {
        await _showCredentials(result);
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  Future<void> _showCredentials(Map<String, dynamic> result) async {
    if (!mounted) return;
    final password = result['password'] as String?;
    final loginId = result['loginId']?.toString() ?? '';
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: Text(password == null ? 'Teacher account exists' : 'Teacher account created'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Teacher ID', style: TextStyle(fontWeight: FontWeight.w600)),
            SelectableText(loginId),
            const SizedBox(height: 14),
            if (password != null) ...[
              const Text('Temporary password', style: TextStyle(fontWeight: FontWeight.w600)),
              SelectableText(password),
              const SizedBox(height: 12),
              const Text('Share privately with the teacher. Expires in 24 hours; teacher must set their own password at first login. Shown once.'),
            ] else
              const Text('This account was already saved. Use Reset password if you no longer have its credentials.'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(
                text: password == null ? loginId : 'Teacher ID: $loginId\nTemporary password: $password',
              ));
              if (!context.mounted) return;
              ScaffoldMessenger.of(this.context).showSnackBar(const SnackBar(content: Text('Copied. Share privately.')));
            },
            child: const Text('Copy'),
          ),
          FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done')),
        ],
      ),
    );
  }

  Future<void> _reset(String uid) async {
    if (_busy.contains(uid)) return;
    final confirm = await _confirm(
      'Reset password?',
      'The old password will stop working. Share the new password privately with this teacher.',
    );
    if (!confirm || !mounted || _busy.contains(uid)) return;
    setState(() => _busy.add(uid));
    try {
      final result = await _service.resetPassword(uid);
      if (mounted) await _showCredentials(result);
    } catch (e) {
      _message(TeacherAccountService.friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(uid));
    }
  }

  Future<void> _setActive(String uid, bool active) async {
    if (_busy.contains(uid)) return;
    final confirm = await _confirm(active ? 'Activate teacher?' : 'Disable teacher?',
        active ? 'Allow this linked teacher account to sign in again.' :
        'Block this account from accessing the teacher portal.');
    if (!confirm || !mounted || _busy.contains(uid)) return;
    setState(() => _busy.add(uid));
    try {
      await _service.setActive(uid, active);
      _message(active ? 'Teacher activated.' : 'Teacher disabled.');
    } catch (e) {
      _message(TeacherAccountService.friendlyError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy.remove(uid));
    }
  }

  Future<void> _editPermissions(String uid, Map<String, dynamic> data) async {
    if (_busy.contains(uid)) return;
    setState(() => _busy.add(uid));
    try {
      final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
        builder: (_) => _TeacherPermissionsScreen(
          service: _service, uid: uid, data: data,
        ),
      ));
      if (saved == true) _message('Teacher access updated.');
    } finally {
      if (mounted) setState(() => _busy.remove(uid));
    }
  }

  Future<bool> _confirm(String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(body),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Confirm')),
          ],
        ),
      ) ?? false;

  Widget _teacherCard(QueryDocumentSnapshot<Map<String, dynamic>> doc, bool online) {
    final d = doc.data();
    final name = d['name']?.toString() ?? 'Teacher';
    final loginId = d['loginId']?.toString() ?? '';
    final classes = List<String>.from(d['classes'] as List? ?? []);
    final subjects = List<String>.from(d['subjects'] as List? ?? []);
    final active = d['active'] == true, busy = _busy.contains(doc.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              CircleAvatar(
                backgroundColor: const Color(0xFF6C63FF).withOpacity(.13),
                child: const Icon(Icons.person_outline, color: Color(0xFF6C63FF)),
              ),
              const SizedBox(width: 10),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(name, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Text(loginId, style: Theme.of(context).textTheme.bodySmall),
              ])),
              Chip(
                label: Text(active ? 'Active' : 'Disabled'),
                backgroundColor: active ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2),
                labelStyle: TextStyle(color: active ? const Color(0xFF166534) : const Color(0xFF991B1B)),
              ),
            ]),
            const SizedBox(height: 12),
            Text('Classes: ${classes.join(', ')}'),
            const SizedBox(height: 4),
            Text('Subjects: ${subjects.join(', ')}'),
            const Divider(),
            if (busy) const LinearProgressIndicator()
            else Wrap(
              spacing: 6,
              children: [
                TextButton.icon(onPressed: online ? () => _editPermissions(doc.id, d) : null,
                    icon: const Icon(Icons.manage_accounts_outlined), label: const Text('Permissions')),
                TextButton.icon(onPressed: online ? () => _reset(doc.id) : null,
                    icon: const Icon(Icons.password_outlined), label: const Text('Reset password')),
                TextButton.icon(onPressed: online ? () => _setActive(doc.id, !active) : null,
                    icon: Icon(active ? Icons.lock_outline : Icons.lock_open_outlined),
                    label: Text(active ? 'Disable' : 'Activate')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Manage Teachers')),
    body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: _teachers,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Padding(
            padding: EdgeInsets.all(24),
            child: Text('Cannot load teacher accounts. Check internet and Firebase access rules.'),
          ));
        }
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final docs = snapshot.data!.docs.toList()..sort((a,b) =>
          (a.data()['name']?.toString() ?? '').compareTo(b.data()['name']?.toString() ?? ''));
        final online = !snapshot.data!.metadata.isFromCache && !snapshot.data!.metadata.hasPendingWrites;
        return Column(children: [
          if (!online) const MaterialBanner(content: Text('Offline display. Connect to manage accounts.'), actions: [SizedBox.shrink()]),
          Expanded(child: docs.isEmpty
            ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.groups_outlined, size: 52),
                SizedBox(height: 10),
                Text('No teachers added'),
              ]))
            : ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: docs.map((doc) => _teacherCard(doc, online)).toList())),
          SafeArea(child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(width: double.infinity, height: 50,
              child: FilledButton.icon(
                icon: const Icon(Icons.person_add_alt_1),
                onPressed: online && !_creating ? _addTeacher : null,
                label: const Text('Add Teacher'),
              )),
          )),
        ]);
      },
    ),
  );
}

class _AddTeacherScreen extends StatefulWidget {
  final TeacherAccountService service;
  const _AddTeacherScreen({required this.service});

  @override
  State<_AddTeacherScreen> createState() => _AddTeacherScreenState();
}

class _AddTeacherScreenState extends State<_AddTeacherScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final Set<String> _classes = {}, _subjects = {};
  late final String _requestId = widget.service.newRequestId();
  bool _saving = false, _attempted = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !(_form.currentState?.validate() ?? false)) return;
    if (_classes.isEmpty || _subjects.isEmpty) {
      setState(() => _error = 'Select at least one class and subject.');
      return;
    }
    setState(() { _saving = true; _attempted = true; _error = null; });
    try {
      final result = await widget.service.create(
        requestId: _requestId, name: _name.text.trim(),
        classes: _classes.toList(), subjects: _subjects.toList(),
      );
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (mounted) setState(() => _error = TeacherAccountService.friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _chips(List<String> values, Set<String> selected) => Wrap(
    spacing: 8, runSpacing: 4,
    children: values.map((value) => FilterChip(
      label: Text(value), selected: selected.contains(value),
      onSelected: _attempted ? null : (on) => setState(() {
        if (on) { selected.add(value); } else { selected.remove(value); }
        _error = null;
      }),
    )).toList(),
  );

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Add Teacher')),
      body: SafeArea(child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(key: _form, child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextFormField(
              controller: _name,
              enabled: !_attempted,
              decoration: const InputDecoration(labelText: 'Teacher name', border: OutlineInputBorder()),
              validator: (v) {
                final length = v?.trim().length ?? 0;
                return length < 2 || length > 100 ? 'Enter a name of 2–100 characters.' : null;
              },
            ),
            const SizedBox(height: 24),
            Text('Assigned classes', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _chips(TeacherAccountService.classes, _classes),
            const SizedBox(height: 24),
            Text('Assigned subjects', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            _chips(TeacherAccountService.subjects, _subjects),
            const SizedBox(height: 20),
            const Text('The teacher will receive a unique login ID and generated password. Academic access is off until you enable it in Permissions.'),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: const TextStyle(color: Colors.red)),
              if (_attempted) const Text('Retry the same form to avoid creating a duplicate. If you leave, refresh the teacher list before adding again.'),
            ],
            const SizedBox(height: 24),
            SizedBox(width: double.infinity, height: 50,
              child: FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.person_add),
                label: Text(_saving ? 'Creating account...' : _attempted ? 'Retry account creation' : 'Create Teacher Account'),
              ),
            ),
          ],
        )),
      )),
    ),
  );
}

class _TeacherPermissionsScreen extends StatefulWidget {
  final TeacherAccountService service;
  final String uid;
  final Map<String, dynamic> data;
  const _TeacherPermissionsScreen({required this.service, required this.uid, required this.data});

  @override
  State<_TeacherPermissionsScreen> createState() => _TeacherPermissionsScreenState();
}

class _TeacherPermissionsScreenState extends State<_TeacherPermissionsScreen> {
  late final Set<String> _classes = (widget.data['classes'] as List? ?? [])
      .whereType<String>().where(TeacherAccountService.classes.contains).toSet();
  late final Set<String> _subjects = (widget.data['subjects'] as List? ?? [])
      .whereType<String>().where(TeacherAccountService.subjects.contains).toSet();
  late final Map<String, bool> _permissions = {
    for (final key in ['viewStudents', 'manageAttendance', 'manageMarks', 'manageTimetable', 'sendNotifications'])
      key: widget.data['permissions'] is Map && widget.data['permissions'][key] == true,
  };
  bool _saving = false;
  String? _error;

  Widget _choices(List<String> options, Set<String> selected) => Wrap(
    spacing: 8, runSpacing: 4,
    children: options.map((v) => FilterChip(
      label: Text(v), selected: selected.contains(v),
      onSelected: _saving ? null : (on) => setState(() {
        if (on) { selected.add(v); } else { selected.remove(v); }
      }),
    )).toList(),
  );
  Widget _permission(String key, String label, String note) => SwitchListTile(
    contentPadding: EdgeInsets.zero, title: Text(label), subtitle: Text(note),
    value: _permissions[key] == true,
    onChanged: _saving ? null : (value) => setState(() => _permissions[key] = value),
  );

  Future<void> _save() async {
    if (_saving) return;
    if (_classes.isEmpty || _subjects.isEmpty) {
      setState(() => _error = 'Select at least one class and subject.');
      return;
    }
    setState(() { _saving = true; _error = null; });
    try {
      await widget.service.setPermissions(
        uid: widget.uid, classes: _classes.toList(), subjects: _subjects.toList(),
        permissions: Map.of(_permissions),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = TeacherAccountService.friendlyError(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      appBar: AppBar(title: const Text('Teacher permissions')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(20), children: [
        Text(widget.data['name']?.toString() ?? 'Teacher', style: Theme.of(context).textTheme.headlineSmall),
        const SizedBox(height: 20),
        Text('Assigned classes', style: Theme.of(context).textTheme.titleMedium),
        _choices(TeacherAccountService.classes, _classes),
        const SizedBox(height: 20),
        Text('Assigned subjects', style: Theme.of(context).textTheme.titleMedium),
        _choices(TeacherAccountService.subjects, _subjects),
        const SizedBox(height: 20),
        Text('Academic access', style: Theme.of(context).textTheme.titleMedium),
        _permission('viewStudents', 'View students', 'Name and roll number in assigned classes.'),
        _permission('manageAttendance', 'Manage attendance', 'Record attendance for assigned subjects and enrolled students.'),
        _permission('manageMarks', 'Manage marks', 'Enter marks for assigned subjects and enrolled students.'),
        _permission('manageTimetable', 'Manage timetable', 'View assigned classes and edit own assigned subject slots.'),
        _permission('sendNotifications', 'Send announcements', 'Send class or individual messages in assigned classes.'),
        const Divider(),
        const ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.lock_outline),
          title: Text('Fees, revenue & owner settings'), subtitle: Text('Always restricted to the owner.')),
        if (_error != null) Text(_error!, style: const TextStyle(color: Colors.red)),
        const SizedBox(height: 16),
        SizedBox(height: 48, child: FilledButton.icon(
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.save_outlined),
          label: Text(_saving ? 'Saving...' : 'Save permissions'),
        )),
      ])),
    ),
  );
}
