import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../services/user_services.dart';
import '../../local/hive_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

class BackupScreen extends StatefulWidget {
  const BackupScreen({super.key});

  @override
  State<BackupScreen> createState() => _BackupScreenState();
}

class _BackupScreenState extends State<BackupScreen>
    with TickerProviderStateMixin {
  bool _syncing = false;
  bool _restoring = false;
  String? _lastBackupTime;
  int _totalRecords = 0;
  bool _loadingMeta = true;

  int _progressStep = 0;
  int _progressTotal = 0;
  String _progressLabel = '';

  static const _collections = ['students', 'attendance', 'fees', 'marks'];

  late AnimationController _fadeController;
  late AnimationController _pulseController;
  late AnimationController _rotateController;
  late AnimationController _progressAnimController;

  late Animation<double> _fadeAnim;
  late Animation<double> _pulseAnim;
  late Animation<double> _rotateAnim;
  late Animation<double> _progressAnim;

  double _targetProgress = 0.0;

  // ── Dashboard palette ─────────────────────────────────────
  static const _accent = Color(0xFF6C63FF);
  static const _accentBg = Color(0xFFEEEDFE);
  static const _green = Color(0xFF059669);
  static const _greenBg = Color(0xFFECFDF5);
  static const _red = Color(0xFFDC2626);
  static const _redBg = Color(0xFFFEF2F2);
  static const _amber = Color(0xFFD97706);
  static const _amberBg = Color(0xFFFFFBEB);
  static const _blue = Color(0xFF0284C7);
  static const _blueBg = Color(0xFFE0F2FE);

  Color _bg(bool dark) =>
      dark ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);
  Color _card(bool dark) => dark ? const Color(0xFF1C1C2E) : Colors.white;
  Color _border(bool dark) => dark
      ? Colors.white.withOpacity(0.07)
      : _accent.withOpacity(0.10);
  Color _textPrimary(bool dark) =>
      dark ? Colors.white : const Color(0xFF1A1A2E);
  Color _textSecondary(bool dark) =>
      dark ? Colors.white60 : const Color(0xFF6B7280);
  Color _textTertiary(bool dark) =>
      dark ? Colors.white30 : const Color(0xFF9CA3AF);

  @override
  void initState() {
    super.initState();

    _fadeController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700));
    _pulseController =
    AnimationController(vsync: this, duration: const Duration(seconds: 2))
      ..repeat(reverse: true);
    _rotateController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 900));
    _progressAnimController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 500));

    _fadeAnim =
        CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);
    _pulseAnim = Tween<double>(begin: 0.94, end: 1.0).animate(
        CurvedAnimation(parent: _pulseController, curve: Curves.easeInOut));
    _rotateAnim = Tween<double>(begin: 0, end: 1).animate(
        CurvedAnimation(parent: _rotateController, curve: Curves.linear));
    _progressAnim = Tween<double>(begin: 0, end: 1).animate(
        CurvedAnimation(
            parent: _progressAnimController, curve: Curves.easeOut));

    _fadeController.forward();
    _loadMeta();
  }

  @override
  void dispose() {
    _fadeController.dispose();
    _pulseController.dispose();
    _rotateController.dispose();
    _progressAnimController.dispose();
    super.dispose();
  }

  void _resetOperationState() {
    if (!mounted) return;
    _rotateController
      ..stop()
      ..reset();
    _progressAnimController
      ..stop()
      ..reset();
    setState(() {
      _syncing = false;
      _restoring = false;
      _progressStep = 0;
      _progressTotal = 0;
      _progressLabel = '';
      _targetProgress = 0.0;
    });
  }

  void _animateProgressTo(double target) {
    _progressAnim = Tween<double>(begin: _targetProgress, end: target).animate(
        CurvedAnimation(
            parent: _progressAnimController, curve: Curves.easeOut));
    _targetProgress = target;
    _progressAnimController
      ..reset()
      ..forward();
  }

  void _updateProgress(int step, int total, String label) {
    if (!mounted) return;
    setState(() {
      _progressStep = step;
      _progressTotal = total;
      _progressLabel = label;
    });
    _animateProgressTo(total > 0 ? step / total : 0);
  }

  String _friendlyError(Object e) {
    if (e is FirebaseException) {
      switch (e.code) {
        case 'unavailable':
          return 'Cannot reach Firebase. Please check your internet connection.';
        case 'permission-denied':
          return 'Permission denied. Please log out and log back in.';
        case 'unauthenticated':
          return 'Session expired. Please log in again.';
        case 'not-found':
          return 'No backup found. Please run a backup first.';
        default:
          return 'Firebase error (${e.code}): ${e.message ?? 'Unknown error'}';
      }
    }
    final msg = e.toString();
    if (msg.contains('SocketException') ||
        msg.contains('UnknownHostException') ||
        msg.contains('NetworkException')) {
      return 'No internet connection. Please check your Wi-Fi or mobile data.';
    }
    return 'Something went wrong. Please try again.\n\n$msg';
  }

  Future<bool> _hasInternet() async {
    final results = await Connectivity().checkConnectivity();
    return !results.contains(ConnectivityResult.none);
  }

  Future<void> _loadMeta() async {
    if (!mounted) return;
    setState(() => _loadingMeta = true);
    try {
      final results = await Future.wait([
        UserService.userCollection('backup_meta')
            .doc('latest')
            .get()
            .timeout(const Duration(seconds: 10)),
        ..._collections.map((col) => UserService.userCollection(col)
            .get()
            .timeout(const Duration(seconds: 10))),
      ]);

      final metaDoc = results[0] as DocumentSnapshot;
      int total = 0;
      for (int i = 1; i < results.length; i++) {
        total += (results[i] as QuerySnapshot).size;
      }
      if (!mounted) return;
      setState(() {
        _totalRecords = total;
        _loadingMeta = false;
        if (metaDoc.exists) {
          final data = metaDoc.data() as Map<String, dynamic>?;
          final ts = data?['lastBackup'] as Timestamp?;
          if (ts != null) {
            _lastBackupTime = _formatDateTime(ts.toDate().toLocal());
          }
        }
      });
    } on FirebaseException catch (e) {
      if (mounted) {
        setState(() {
          _loadingMeta = false;
          if (e.code == 'unavailable') {
            _lastBackupTime = 'Offline – tap to retry';
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loadingMeta = false);
    }
  }

  String _formatDateTime(DateTime dt) {
    final now = DateTime.now();
    final diff = now.difference(dt);
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    return '${dt.day}/${dt.month}/${dt.year}  '
        '${dt.hour.toString().padLeft(2, '0')}:'
        '${dt.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _commitInChunks(
      List<MapEntry<String, dynamic>> entries,
      CollectionReference colRef,
      ) async {
    for (int i = 0; i < entries.length; i += 499) {
      final batch = FirebaseFirestore.instance.batch();
      final end = (i + 499) > entries.length ? entries.length : i + 499;
      for (final e in entries.sublist(i, end)) {
        batch.set(colRef.doc(e.key), e.value as Map<String, dynamic>);
      }
      await batch.commit();
    }
  }

  Future<void> _deleteInChunks(List<DocumentSnapshot> docs) async {
    for (int i = 0; i < docs.length; i += 499) {
      final batch = FirebaseFirestore.instance.batch();
      final end = (i + 499) > docs.length ? docs.length : i + 499;
      for (final d in docs.sublist(i, end)) {
        batch.delete(d.reference);
      }
      await batch.commit();
    }
  }

  // ── BACKUP ─────────────────────────────────────────────────
  Future<void> _backupNow() async {
    final local = HiveService.current;
    if (!local.ready || local.pendingCount > 0 || local.syncing) {
      _showResultPopup(success: false, title: 'Sync Required',
          message: 'Complete local data sync before using cloud backup or restore.',
          icon: Icons.sync_problem);
      return;
    }
    if (!await _hasInternet()) {
      _showResultPopup(
          success: false,
          title: 'No Internet',
          message: 'Please check your Wi-Fi or mobile data and try again.',
          icon: Icons.wifi_off_rounded);
      return;
    }
    HapticFeedback.lightImpact();
    _targetProgress = 0.0;
    _progressAnimController.reset();
    setState(() {
      _syncing = true;
      _progressStep = 0;
      _progressTotal = _collections.length + 1;
      _progressLabel = 'Starting backup…';
    });
    _rotateController.repeat();

    try {
      final List<QuerySnapshot> snapshots = [];
      for (int i = 0; i < _collections.length; i++) {
        final col = _collections[i];
        _updateProgress(i, _collections.length + 1,
            'Loading ${_capitalize(col)}… (${i + 1}/${_collections.length})');
        final snap = await UserService.userCollection(col)
            .get()
            .timeout(const Duration(seconds: 15));
        snapshots.add(snap);
      }

      int total = 0;
      for (int i = 0; i < _collections.length; i++) {
        final col = _collections[i];
        final snap = snapshots[i];
        total += snap.size;
        _updateProgress(i + 1, _collections.length + 1,
            'Saving ${_capitalize(col)}… (${i + 1}/${_collections.length})');
        final docs = <String, dynamic>{
          for (final doc in snap.docs) doc.id: doc.data()
        };
        await UserService.userCollection('backup_data').doc(col).set({
          'docs': docs,
          'backedUpAt': FieldValue.serverTimestamp(),
          'count': snap.size,
        }).timeout(const Duration(seconds: 30));
      }

      _updateProgress(
          _collections.length + 1, _collections.length + 1, 'Saving metadata…');
      await UserService.userCollection('backup_meta').doc('latest').set({
        'lastBackup': FieldValue.serverTimestamp(),
        'totalRecords': total,
        'collections': _collections,
      }).timeout(const Duration(seconds: 15));

      await Future.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;

      final backedUpTotal = total;
      _resetOperationState();
      setState(() {
        _lastBackupTime = 'Just now';
        _totalRecords = backedUpTotal;
      });
      HapticFeedback.heavyImpact();
      _showResultPopup(
          success: true,
          title: 'Backup Complete!',
          message: '$backedUpTotal records saved to the cloud.',
          icon: Icons.cloud_done_rounded);
    } on FirebaseException catch (e) {
      if (!mounted) return;
      _resetOperationState();
      HapticFeedback.vibrate();
      _showResultPopup(
          success: false,
          title: e.code == 'unavailable' ? 'No Connection' : 'Backup Failed',
          message: _friendlyError(e),
          icon: e.code == 'unavailable'
              ? Icons.wifi_off_rounded
              : Icons.cloud_off_rounded);
    } catch (e) {
      if (!mounted) return;
      _resetOperationState();
      HapticFeedback.vibrate();
      _showResultPopup(
          success: false,
          title: 'Backup Failed',
          message: _friendlyError(e),
          icon: Icons.cloud_off_rounded);
    }
  }

  // ── RESTORE ────────────────────────────────────────────────
  Future<void> _restoreData() async {
    final local = HiveService.current;
    if (!local.ready || local.pendingCount > 0 || local.syncing) {
      _showResultPopup(success: false, title: 'Sync Required',
          message: 'Complete local data sync before using cloud backup or restore.',
          icon: Icons.sync_problem);
      return;
    }
    if (!await _hasInternet()) {
      _showResultPopup(
          success: false,
          title: 'No Internet',
          message: 'Please check your Wi-Fi or mobile data and try again.',
          icon: Icons.wifi_off_rounded);
      return;
    }

    final confirmed = await _showConfirmDialog(
      title: 'Restore Data?',
      body:
      'This will overwrite your current data with the last backup. This cannot be undone.',
      confirmLabel: 'Restore',
      confirmColor: _red,
    );
    if (confirmed != true) return;

    HapticFeedback.mediumImpact();
    _targetProgress = 0.0;
    _progressAnimController.reset();
    setState(() {
      _restoring = true;
      _progressStep = 0;
      _progressTotal = _collections.length * 2;
      _progressLabel = 'Loading backup…';
    });
    _rotateController.repeat();

    try {
      final List<DocumentSnapshot> backupDocs = [];
      for (int i = 0; i < _collections.length; i++) {
        final col = _collections[i];
        _updateProgress(i, _collections.length * 2,
            'Fetching backup for ${_capitalize(col)}…');
        final doc = await UserService.userCollection('backup_data')
            .doc(col)
            .get()
            .timeout(const Duration(seconds: 15));
        backupDocs.add(doc);
      }

      for (int i = 0; i < _collections.length; i++) {
        if (!backupDocs[i].exists) {
          if (!mounted) return;
          _resetOperationState();
          _showResultPopup(
              success: false,
              title: 'Backup Not Found',
              message:
              'No backup for "${_capitalize(_collections[i])}". Run a full backup first.',
              icon: Icons.search_off_rounded);
          return;
        }
      }

      int step = 0, restoredTotal = 0;
      for (int i = 0; i < _collections.length; i++) {
        final col = _collections[i];
        final colData = (backupDocs[i].data()
        as Map<String, dynamic>)['docs'] as Map<String, dynamic>?;
        if (colData == null) continue;

        _updateProgress(++step, _collections.length * 2,
            'Clearing ${_capitalize(col)}…');
        final existing = await UserService.userCollection(col)
            .get()
            .timeout(const Duration(seconds: 20));
        await _deleteInChunks(existing.docs);

        _updateProgress(++step, _collections.length * 2,
            'Restoring ${_capitalize(col)}…');
        await _commitInChunks(
            colData.entries.toList(), UserService.userCollection(col));
        restoredTotal += colData.length;
      }

      await Future.delayed(const Duration(milliseconds: 400));
      if (!mounted) return;
      _resetOperationState();
      HapticFeedback.heavyImpact();
      _showResultPopup(
          success: true,
          title: 'Restore Complete!',
          message: '$restoredTotal records restored successfully.',
          icon: Icons.task_alt_rounded);
      _loadMeta();
    } on FirebaseException catch (e) {
      if (!mounted) return;
      _resetOperationState();
      HapticFeedback.vibrate();
      _showResultPopup(
          success: false,
          title: e.code == 'unavailable' ? 'No Connection' : 'Restore Failed',
          message: _friendlyError(e),
          icon: e.code == 'unavailable'
              ? Icons.wifi_off_rounded
              : Icons.error_outline_rounded);
    } catch (e) {
      if (!mounted) return;
      _resetOperationState();
      HapticFeedback.vibrate();
      _showResultPopup(
          success: false,
          title: 'Restore Failed',
          message: _friendlyError(e),
          icon: Icons.error_outline_rounded);
    }
  }

  String _capitalize(String s) =>
      s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  void _showResultPopup({
    required bool success,
    required String title,
    required String message,
    required IconData icon,
  }) {
    if (!mounted) return;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showDialog(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withOpacity(0.55),
      builder: (_) => _ResultPopup(
        success: success,
        title: title,
        message: message,
        icon: icon,
        isDark: isDark,
      ),
    );
  }

  Future<bool?> _showConfirmDialog({
    required String title,
    required String body,
    required String confirmLabel,
    required Color confirmColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return showDialog<bool>(
      context: context,
      barrierColor: Colors.black.withOpacity(0.55),
      builder: (ctx) => AlertDialog(
        backgroundColor: _card(isDark),
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(title,
            style: TextStyle(
                color: _textPrimary(isDark),
                fontWeight: FontWeight.w700,
                fontSize: 17)),
        content: Text(body,
            style:
            TextStyle(color: _textSecondary(isDark), fontSize: 13.5)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: TextStyle(color: _textSecondary(isDark))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: confirmColor,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirmLabel,
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════════
  //  BUILD
  // ════════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: _bg(isDark),
      appBar: AppBar(
        backgroundColor: _bg(isDark),
        elevation: 0,
        systemOverlayStyle:
        isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        leading: GestureDetector(
          onTap: () => Navigator.pop(context),
          child: Container(
            margin: const EdgeInsets.only(left: 16),
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: _card(isDark),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: _border(isDark), width: 0.5),
            ),
            child: Icon(Icons.arrow_back_rounded,
                color: _textPrimary(isDark), size: 20),
          ),
        ),
        titleSpacing: 8,
        title: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: _blueBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child:
              const Icon(Icons.cloud_sync_rounded, color: _blue, size: 17),
            ),
            const SizedBox(width: 10),
            Text(
              'Cloud Backup',
              style: TextStyle(
                color: _textPrimary(isDark),
                fontWeight: FontWeight.w700,
                fontSize: 18,
                letterSpacing: -0.3,
              ),
            ),
          ],
        ),
        actions: [
          if (!_loadingMeta && _lastBackupTime == 'Offline – tap to retry')
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: GestureDetector(
                onTap: _loadMeta,
                child: Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: _amberBg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child:
                  const Icon(Icons.refresh_rounded, color: _amber, size: 18),
                ),
              ),
            ),
        ],
      ),
      body: FadeTransition(
        opacity: _fadeAnim,
        child: SingleChildScrollView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildStatusCard(isDark),
              const SizedBox(height: 16),
              _buildStatsRow(isDark),
              const SizedBox(height: 24),
              _buildSectionLabel('Collections', isDark),
              const SizedBox(height: 10),
              _buildCollectionsList(isDark),
              const SizedBox(height: 24),
              _buildSectionLabel('Actions', isDark),
              const SizedBox(height: 10),
              _buildBackupButton(isDark),
              const SizedBox(height: 10),
              _buildRestoreButton(isDark),
              const SizedBox(height: 16),
              _buildInfoNote(isDark),
            ],
          ),
        ),
      ),
    );
  }

  // ── Section label (matches dashboard _sectionHeader style) ─
  Widget _buildSectionLabel(String title, bool isDark) {
    return Text(
      title,
      style: TextStyle(
        color: _textPrimary(isDark),
        fontSize: 15,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
    );
  }

  // ── Status card ───────────────────────────────────────────
  Widget _buildStatusCard(bool isDark) {
    final busy = _syncing || _restoring;

    // icon & colors driven by state
    final iconColor = _restoring ? _red : _accent;
    final iconBg = _restoring ? _redBg : _accentBg;
    final progressColor = _restoring ? _red : _accent;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: _card(isDark),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _border(isDark), width: 0.5),
      ),
      child: Column(
        children: [
          // ── Icon ──────────────────────────────────────────
          AnimatedBuilder(
            animation: busy ? _rotateAnim : _pulseAnim,
            builder: (_, child) {
              if (busy) {
                return Transform.rotate(
                    angle: _rotateAnim.value * 6.28318, child: child);
              }
              return Transform.scale(scale: _pulseAnim.value, child: child);
            },
            child: Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: iconBg,
                border: Border.all(
                    color: iconColor.withOpacity(0.25), width: 1.5),
              ),
              child: Icon(
                _syncing
                    ? Icons.sync_rounded
                    : _restoring
                    ? Icons.restore_rounded
                    : Icons.cloud_done_rounded,
                color: iconColor,
                size: 32,
              ),
            ),
          ),

          const SizedBox(height: 14),

          // ── Title ──────────────────────────────────────────
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 250),
            child: Text(
              _syncing
                  ? 'Backing up…'
                  : _restoring
                  ? 'Restoring…'
                  : 'Cloud Sync Active',
              key: ValueKey(_syncing
                  ? 'syncing'
                  : _restoring
                  ? 'restoring'
                  : 'idle'),
              style: TextStyle(
                color: _textPrimary(isDark),
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
          ),

          const SizedBox(height: 6),

          // ── Subtitle / progress ───────────────────────────
          AnimatedSize(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeInOut,
            child: busy && _progressTotal > 0
                ? Column(
              children: [
                const SizedBox(height: 4),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: Text(
                    _progressLabel,
                    key: ValueKey(_progressLabel),
                    style: TextStyle(
                        color: _textSecondary(isDark),
                        fontSize: 12.5),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 10),
                AnimatedBuilder(
                  animation: _progressAnim,
                  builder: (_, __) => ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: _progressAnim.value,
                      minHeight: 6,
                      backgroundColor:
                      progressColor.withOpacity(0.12),
                      valueColor: AlwaysStoppedAnimation<Color>(
                          progressColor),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment:
                  MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Step $_progressStep of $_progressTotal',
                      style: TextStyle(
                          color: _textTertiary(isDark),
                          fontSize: 11),
                    ),
                    AnimatedBuilder(
                      animation: _progressAnim,
                      builder: (_, __) => Text(
                        '${(_progressAnim.value * 100).toInt()}%',
                        style: TextStyle(
                          color: progressColor,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            )
                : _loadingMeta
                ? Container(
              height: 14,
              width: 140,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(
                color: _textTertiary(isDark).withOpacity(0.15),
                borderRadius: BorderRadius.circular(4),
              ),
            )
                : GestureDetector(
              onTap: _lastBackupTime ==
                  'Offline – tap to retry'
                  ? _loadMeta
                  : null,
              child: Row(
                mainAxisAlignment:
                MainAxisAlignment.center,
                children: [
                  Icon(
                    _lastBackupTime ==
                        'Offline – tap to retry'
                        ? Icons.wifi_off_rounded
                        : Icons.access_time_rounded,
                    size: 13,
                    color: _lastBackupTime ==
                        'Offline – tap to retry'
                        ? _red
                        : _textTertiary(isDark),
                  ),
                  const SizedBox(width: 5),
                  Text(
                    'Last backup: ${_lastBackupTime ?? 'Never'}',
                    style: TextStyle(
                      color: _lastBackupTime ==
                          'Offline – tap to retry'
                          ? _red
                          : _textTertiary(isDark),
                      fontSize: 12.5,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // ── Stats row (3 cards — same pattern as dashboard) ────────
  Widget _buildStatsRow(bool isDark) {
    final stats = [
      {
        'label': 'COLLECTIONS',
        'value': '${_collections.length}',
        'icon': Icons.folder_rounded,
        'color': _accent,
        'bg': _accentBg,
      },
      {
        'label': 'RECORDS',
        'value': _loadingMeta ? '—' : '$_totalRecords',
        'icon': Icons.storage_rounded,
        'color': _green,
        'bg': _greenBg,
      },
      {
        'label': 'STATUS',
        'value': 'Secure',
        'icon': Icons.verified_user_rounded,
        'color': _amber,
        'bg': _amberBg,
      },
    ];

    return Row(
      children: stats.asMap().entries.map((entry) {
        final i = entry.key;
        final s = entry.value;
        final color = s['color'] as Color;
        final bg =
        isDark ? color.withOpacity(0.15) : s['bg'] as Color;

        return Expanded(
          child: Padding(
            padding: EdgeInsets.only(left: i == 0 ? 0 : 8),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _card(isDark),
                borderRadius: BorderRadius.circular(14),
                border:
                Border.all(color: _border(isDark), width: 0.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Icon(s['icon'] as IconData,
                        color: color, size: 16),
                  ),
                  const SizedBox(height: 10),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 300),
                    child: _loadingMeta && s['label'] == 'RECORDS'
                        ? Container(
                      height: 18,
                      width: 32,
                      decoration: BoxDecoration(
                        color: color.withOpacity(0.12),
                        borderRadius:
                        BorderRadius.circular(4),
                      ),
                    )
                        : Text(
                      s['value'] as String,
                      key: ValueKey(s['value']),
                      style: TextStyle(
                        color: _textPrimary(isDark),
                        fontWeight: FontWeight.w700,
                        fontSize: 18,
                        letterSpacing: -0.4,
                      ),
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    s['label'] as String,
                    style: TextStyle(
                      color: _textTertiary(isDark),
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  // ── Collections list (module-card style) ──────────────────
  Widget _buildCollectionsList(bool isDark) {
    final meta = {
      'students': {
        'icon': Icons.people_alt_rounded,
        'color': _accent,
        'bg': _accentBg,
        'subtitle': 'Student records & info',
      },
      'attendance': {
        'icon': Icons.fact_check_rounded,
        'color': _green,
        'bg': _greenBg,
        'subtitle': 'Daily attendance data',
      },
      'fees': {
        'icon': Icons.account_balance_wallet_rounded,
        'color': _red,
        'bg': _redBg,
        'subtitle': 'Fee payments & dues',
      },
      'marks': {
        'icon': Icons.bar_chart_rounded,
        'color': _amber,
        'bg': _amberBg,
        'subtitle': 'Exam scores & results',
      },
    };

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card(isDark),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _border(isDark), width: 0.5),
      ),
      child: Column(
        children: _collections.asMap().entries.map((entry) {
          final i = entry.key;
          final col = entry.value;
          final m = meta[col]!;
          final color = m['color'] as Color;
          final bg =
          isDark ? color.withOpacity(0.15) : m['bg'] as Color;

          return Column(
            children: [
              if (i != 0)
                Divider(
                    height: 1,
                    thickness: 0.5,
                    color: _border(isDark)),
              if (i != 0) const SizedBox(height: 10),
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(m['icon'] as IconData,
                        color: color, size: 18),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment:
                      CrossAxisAlignment.start,
                      children: [
                        Text(
                          _capitalize(col),
                          style: TextStyle(
                            color: _textPrimary(isDark),
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          m['subtitle'] as String,
                          style: TextStyle(
                              color: _textTertiary(isDark),
                              fontSize: 11),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: _greenBg,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'Included',
                      style: TextStyle(
                        color: _green,
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
            ],
          );
        }).toList(),
      ),
    );
  }

  // ── Backup button (gradient banner, same as PDF export) ───
  Widget _buildBackupButton(bool isDark) {
    final busy = _syncing || _restoring;
    return GestureDetector(
      onTap: busy ? null : _backupNow,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: busy
                ? [
              _accent.withOpacity(0.35),
              const Color(0xFF8B85FF).withOpacity(0.35)
            ]
                : [_accent, const Color(0xFF8B85FF)],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: Colors.white.withOpacity(0.20),
                borderRadius: BorderRadius.circular(12),
              ),
              child: _syncing
                  ? const Padding(
                padding: EdgeInsets.all(10),
                child: CircularProgressIndicator(
                    color: Colors.white, strokeWidth: 2.5),
              )
                  : const Icon(Icons.cloud_upload_rounded,
                  color: Colors.white, size: 22),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _syncing ? 'Backing up…' : 'Backup Now',
                    style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        letterSpacing: -0.2),
                  ),
                  const SizedBox(height: 2),
                  const Text(
                    'Upload all data to the cloud',
                    style: TextStyle(
                        color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: const [
                  Icon(Icons.upload_rounded,
                      color: _accent, size: 13),
                  SizedBox(width: 4),
                  Text('Sync',
                      style: TextStyle(
                          color: _accent,
                          fontWeight: FontWeight.w700,
                          fontSize: 12)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ── Restore button ────────────────────────────────────────
  Widget _buildRestoreButton(bool isDark) {
    final busy = _syncing || _restoring;
    return GestureDetector(
      onTap: busy ? null : _restoreData,
      child: AnimatedOpacity(
        opacity: busy ? 0.5 : 1.0,
        duration: const Duration(milliseconds: 200),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _card(isDark),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
                color: _red.withOpacity(0.30), width: 0.8),
          ),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: _redBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: _restoring
                    ? const Padding(
                  padding: EdgeInsets.all(10),
                  child: CircularProgressIndicator(
                      color: _red, strokeWidth: 2.5),
                )
                    : const Icon(Icons.restore_rounded,
                    color: _red, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _restoring
                          ? 'Restoring…'
                          : 'Restore from Backup',
                      style: TextStyle(
                          color: _textPrimary(isDark),
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          letterSpacing: -0.2),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Overwrite data with last backup',
                      style: TextStyle(
                          color: _textTertiary(isDark),
                          fontSize: 11),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded,
                  color: _textTertiary(isDark), size: 20),
            ],
          ),
        ),
      ),
    );
  }

  // ── Info note ─────────────────────────────────────────────
  Widget _buildInfoNote(bool isDark) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isDark ? _amberBg.withOpacity(0.06) : _amberBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
            color: _amber.withOpacity(0.20), width: 0.8),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded,
              color: _amber, size: 16),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Backups are stored securely in Firebase Cloud Firestore under your account. '
                  'Restoring will overwrite all current data with the most recent backup.',
              style: TextStyle(
                color: _textSecondary(isDark),
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════
//  Result Popup — dashboard-themed
// ════════════════════════════════════════════════════════════
class _ResultPopup extends StatefulWidget {
  final bool success;
  final String title;
  final String message;
  final IconData icon;
  final bool isDark;

  const _ResultPopup({
    required this.success,
    required this.title,
    required this.message,
    required this.icon,
    required this.isDark,
  });

  @override
  State<_ResultPopup> createState() => _ResultPopupState();
}

class _ResultPopupState extends State<_ResultPopup>
    with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _scaleAnim;
  late Animation<double> _fadeAnim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 380));
    _scaleAnim = Tween<double>(begin: 0.80, end: 1.0).animate(
        CurvedAnimation(parent: _ctrl, curve: Curves.easeOutBack));
    _fadeAnim =
        CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _ctrl.forward();
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accent =
    widget.success ? const Color(0xFF059669) : const Color(0xFFDC2626);
    final accentBg =
    widget.success ? const Color(0xFFECFDF5) : const Color(0xFFFEF2F2);
    final cardColor =
    widget.isDark ? const Color(0xFF1C1C2E) : Colors.white;
    final borderColor = widget.isDark
        ? Colors.white.withOpacity(0.07)
        : const Color(0xFF6C63FF).withOpacity(0.10);
    final textPrimary =
    widget.isDark ? Colors.white : const Color(0xFF1A1A2E);
    final textSecondary =
    widget.isDark ? Colors.white60 : const Color(0xFF6B7280);

    return FadeTransition(
      opacity: _fadeAnim,
      child: Dialog(
        backgroundColor: Colors.transparent,
        insetPadding:
        const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: ScaleTransition(
          scale: _scaleAnim,
          child: Container(
            padding: const EdgeInsets.all(26),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: borderColor, width: 0.5),
              boxShadow: [
                BoxShadow(
                    color: Colors.black.withOpacity(0.15),
                    blurRadius: 32,
                    offset: const Offset(0, 12)),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Icon circle
                Container(
                  width: 68,
                  height: 68,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: accentBg,
                    border: Border.all(
                        color: accent.withOpacity(0.25), width: 1.5),
                  ),
                  child: Icon(widget.icon, color: accent, size: 30),
                ),

                const SizedBox(height: 18),

                Text(
                  widget.title,
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 8),

                Text(
                  widget.message,
                  style: TextStyle(
                      color: textSecondary,
                      fontSize: 13,
                      height: 1.5),
                  textAlign: TextAlign.center,
                ),

                const SizedBox(height: 24),

                GestureDetector(
                  onTap: () => Navigator.pop(context),
                  child: Container(
                    width: double.infinity,
                    height: 48,
                    decoration: BoxDecoration(
                      color: accent,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    alignment: Alignment.center,
                    child: const Text(
                      'Done',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
