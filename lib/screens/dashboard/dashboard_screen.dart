import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../Students/student_list_screen.dart';
import '../attendance/attendance_screen.dart';
import '../fees/fees_screen.dart';
import '../marks/marks_screen.dart';
import '../backup/backup_screen.dart';
import '../profile/profile_screen.dart';
import '../teacher/manage_teachers_screen.dart';
import '../student/manage_student_accounts_screen.dart';
import '../erp/timetable_screen.dart';
import '../erp/announcements_screen.dart';
import '../erp/fee_reminders_screen.dart';
import '../../services/user_services.dart';
import '../../local/hive_service.dart';

class DashboardScreen extends StatefulWidget {
  final Function(bool)? onThemeChanged;

  const DashboardScreen({
    super.key,
    this.onThemeChanged,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with TickerProviderStateMixin {
  int selectedIndex = 0;

  late AnimationController _fadeController;
  late AnimationController _slideController;
  late Animation<double> _fadeAnim;
  late Animation<Offset> _slideAnim;

  String _coachingName = "My Coaching";
  bool _loadingName = true;
  bool _loadingStats = true;
  HiveService? _localStore;
  StreamSubscription<void>? _localSubscription;
  String? _localError;

  List<Map<String, dynamic>> _stats = [
    {
      "label": "STUDENTS",
      "value": "—",
      "icon": Icons.people_alt_rounded,
      "color": const Color(0xFF6C63FF),
      "bgColor": const Color(0xFFEEEDFE),
    },
    {
      "label": "PRESENT",
      "value": "—",
      "icon": Icons.check_circle_rounded,
      "color": const Color(0xFF059669),
      "bgColor": const Color(0xFFECFDF5),
    },
    {
      "label": "EXAMS",
      "value": "—",
      "icon": Icons.assignment_rounded,
      "color": const Color(0xFFD97706),
      "bgColor": const Color(0xFFFFFBEB),
    },
  ];

  @override
  void initState() {
    super.initState();

    _fadeController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 700));
    _slideController = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 600));

    _fadeAnim =
        CurvedAnimation(parent: _fadeController, curve: Curves.easeOut);
    _slideAnim = Tween<Offset>(
        begin: const Offset(0, 0.06), end: Offset.zero)
        .animate(CurvedAnimation(
        parent: _slideController, curve: Curves.easeOut));

    _fadeController.forward();
    _slideController.forward();
    _loadCoachingName();
    _openLocal();
  }

  Future<void> _openLocal() async {
    try {
      final store = await HiveService.openFor(UserService.uid);
      if (!mounted) return;
      _localSubscription?.cancel();
      _localSubscription = store.changes.listen((_) {
        if (mounted) {
          setState(() {});
          unawaited(_loadStats());
        }
      });
      setState(() { _localStore = store; _localError = null; });
      await _loadStats();
    } catch (e) {
      if (mounted) setState(() => _localError = e.toString());
    }
  }

  Future<void> _showSyncStatus() async {
    final store = _localStore;
    if (store == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StreamBuilder<void>(
        stream: store.changes,
        builder: (_, __) => AlertDialog(
          title: Text(store.blockedMessage != null ? 'Sync needs review' : 'Local data and sync'),
          content: Text(
            !store.ready ? 'Connect to the internet once to download all records before working offline.'
                : 'Pending operations: ${store.pendingCount}\n'
                  '${store.blockedMessage ?? store.lastError ?? (store.pendingCount == 0 ? "No unsynced changes" : "Saved locally. Sync will retry automatically.")}'
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
            if (store.blockedMessage != null)
              TextButton(onPressed: () async {
                final confirmed = await showDialog<bool>(
                  context: ctx,
                  builder: (c) => AlertDialog(
                    title: const Text('Discard unsynced operation?'),
                    content: Text('This removes the local draft, not a confirmed cloud record. '
                        'If money was actually received, verify the receipt and settle it manually before discarding. '
                        'Action: ${store.firstPendingKind}.'),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(c,false), child: const Text('Cancel')),
                      TextButton(onPressed: () => Navigator.pop(c,true), child: const Text('Discard draft')),
                    ],
                  ),
                );
                if (confirmed == true) await store.discardConflict();
              }, child: const Text('Discard draft')),
            TextButton(
              onPressed: store.syncing ? null : () async {
                if (store.blockedMessage != null) {
                  await store.retryConflict();
                } else {
                  await store.syncNow();
                }
              },
              child: const Text('Retry sync'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadCoachingName() async {
    try {
      final doc = await UserService.userCollection("profile")
          .doc(UserService.uid)
          .get()
          .timeout(const Duration(seconds: 8));

      if (mounted && doc.exists) {
        final name =
        (doc.data() as Map<String, dynamic>?)?["coachingName"] as String?;
        if (name != null && name.trim().isNotEmpty) {
          setState(() {
            _coachingName = name.trim();
            _loadingName = false;
          });
          return;
        }
      }
    } catch (_) {}

    if (mounted) setState(() => _loadingName = false);
  }

  Future<void> _loadStats() async {
    if (_localStore?.ready != true) return;
    try {
      final today = DateTime.now();
      final todayStr =
          "${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}";

      final results = await Future.wait([
        HiveService.collection("students").get(),
        HiveService.collection("attendance")
            .where("dateStr", isEqualTo: todayStr)
            .where("status", isEqualTo: "Present")
            .get(),
        HiveService.collection("marks").get(),
      ]);

      final studentCount = results[0].size;
      final presentCount = results[1].docs.map((d) => d['studentId']?.toString() ?? d.id).toSet().length;
      final examsCount = results[2].size;

      if (!mounted) return;

      setState(() {
        _loadingStats = false;
        _stats = [
          {
            "label": "STUDENTS",
            "value": "$studentCount",
            "icon": Icons.people_alt_rounded,
            "color": const Color(0xFF6C63FF),
            "bgColor": const Color(0xFFEEEDFE),
          },
          {
            "label": "PRESENT",
            "value": "$presentCount",
            "icon": Icons.check_circle_rounded,
            "color": const Color(0xFF059669),
            "bgColor": const Color(0xFFECFDF5),
          },
          {
            "label": "EXAMS",
            "value": "$examsCount",
            "icon": Icons.assignment_rounded,
            "color": const Color(0xFFD97706),
            "bgColor": const Color(0xFFFFFBEB),
          },
        ];
      });
    } catch (e) {
      debugPrint("Stats load error: $e");
      if (mounted) setState(() => _loadingStats = false);
    }
  }

  @override
  void dispose() {
    _localSubscription?.cancel();
    _fadeController.dispose();
    _slideController.dispose();
    super.dispose();
  }

  void _navigate(Widget screen) {
    if (_localStore?.ready != true) {
      _showSyncStatus();
      return;
    }
    HapticFeedback.lightImpact();
    Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
  }

  void _onNavTap(int index) {
    HapticFeedback.selectionClick();
    setState(() => selectedIndex = index);
    _fadeController.reset();
    _slideController.reset();
    _fadeController.forward();
    _slideController.forward();
  }

  String _greeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return "Good Morning";
    if (hour < 17) return "Good Afternoon";
    return "Good Evening";
  }

  List<Map<String, dynamic>> get _modules => [
    {
      "title": "Students",
      "subtitle": "Manage class records",
      "icon": Icons.people_alt_rounded,
      "iconColor": const Color(0xFF6C63FF),
      "iconBg": const Color(0xFFEEEDFE),
      "onTap": () => _navigate(const StudentListScreen()),
    },
    {
      "title": "Attendance",
      "subtitle": "Daily tracking",
      "icon": Icons.fact_check_rounded,
      "iconColor": const Color(0xFF059669),
      "iconBg": const Color(0xFFECFDF5),
      "onTap": () => _navigate(const AttendanceScreen()),
    },
    {
      "title": "Fees",
      "subtitle": "Payments & dues",
      "icon": Icons.account_balance_wallet_rounded,
      "iconColor": const Color(0xFFDC2626),
      "iconBg": const Color(0xFFFEF2F2),
      "onTap": () => _navigate(const FeesScreen()),
    },
    {
      "title": "Marks",
      "subtitle": "Exam scores",
      "icon": Icons.bar_chart_rounded,
      "iconColor": const Color(0xFFD97706),
      "iconBg": const Color(0xFFFFFBEB),
      "onTap": () => _navigate(const MarksScreen()),
    },
    {
      "title": "Student Accounts",
      "subtitle": "Generate login IDs",
      "icon": Icons.badge_rounded,
      "iconColor": const Color(0xFF2563EB),
      "iconBg": const Color(0xFFEFF6FF),
      "onTap": () => _navigate(const ManageStudentAccountsScreen()),
    },
    {
      "title": "Teachers",
      "subtitle": "Accounts & assigned classes",
      "icon": Icons.co_present_rounded,
      "iconColor": const Color(0xFF2563EB),
      "iconBg": const Color(0xFFEFF6FF),
      "onTap": () => _navigate(const ManageTeachersScreen()),
    },
    {
      "title": "Timetable",
      "subtitle": "Weekly class schedule",
      "icon": Icons.calendar_month_rounded,
      "iconColor": const Color(0xFF6C63FF),
      "iconBg": const Color(0xFFEEEDFE),
      "onTap": () => _navigate(const TimetableScreen()),
    },
    {
      "title": "Announcements",
      "subtitle": "Class & student messages",
      "icon": Icons.campaign_rounded,
      "iconColor": const Color(0xFF2563EB),
      "iconBg": const Color(0xFFEFF6FF),
      "onTap": () => _navigate(const AnnouncementsScreen()),
    },
    {
      "title": "Fee Reminders",
      "subtitle": "Automatic balance notices",
      "icon": Icons.notifications_active_outlined,
      "iconColor": const Color(0xFFD97706),
      "iconBg": const Color(0xFFFFFBEB),
      "onTap": () => _navigate(const FeeRemindersScreen()),
    },
  ];

  List<Map<String, dynamic>> get _quickActions => [
    {
      "label": "Attendance",
      "icon": Icons.fact_check_rounded,
      "iconColor": const Color(0xFF059669),
      "iconBg": const Color(0xFFECFDF5),
      "onTap": () => _navigate(const AttendanceScreen()),
    },
    {
      "label": "Add Fees",
      "icon": Icons.add_card_rounded,
      "iconColor": const Color(0xFFDC2626),
      "iconBg": const Color(0xFFFEF2F2),
      "onTap": () => _navigate(const FeesScreen()),
    },
    {
      "label": "Students",
      "icon": Icons.person_add_rounded,
      "iconColor": const Color(0xFF6C63FF),
      "iconBg": const Color(0xFFEEEDFE),
      "onTap": () => _navigate(const StudentListScreen()),
    },
  ];

  Widget _dashboardHome() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);
    final cardColor = isDark ? const Color(0xFF1C1C2E) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withOpacity(0.07)
        : const Color(0xFF6C63FF).withOpacity(0.10);
    final textPrimary = isDark ? Colors.white : const Color(0xFF1A1A2E);
    final textSecondary = isDark ? Colors.white60 : const Color(0xFF6B7280);
    final textTertiary = isDark ? Colors.white30 : const Color(0xFF9CA3AF);

    return Scaffold(
      backgroundColor: bgColor,
      body: FadeTransition(
        opacity: _fadeAnim,
        child: SlideTransition(
          position: _slideAnim,
          child: CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              SliverAppBar(
                expandedHeight: 140,
                floating: false,
                pinned: true,
                backgroundColor: bgColor,
                elevation: 0,
                systemOverlayStyle: isDark
                    ? SystemUiOverlayStyle.light
                    : SystemUiOverlayStyle.dark,
                flexibleSpace: FlexibleSpaceBar(
                  background: Container(
                    color: bgColor,
                    padding: const EdgeInsets.fromLTRB(20, 56, 20, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: const Color(0xFF6C63FF),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.school_rounded,
                              color: Colors.white, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(_greeting(),
                                  style: TextStyle(
                                      color: textSecondary,
                                      fontSize: 12,
                                      letterSpacing: 0.2)),
                              const SizedBox(height: 2),
                              _loadingName
                                  ? Container(
                                height: 20,
                                width: 150,
                                decoration: BoxDecoration(
                                  color: textTertiary.withOpacity(0.2),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                              )
                                  : Text(
                                _coachingName,
                                style: TextStyle(
                                    color: textPrimary,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        _notifButton(cardColor, borderColor, textPrimary),
                      ],
                    ),
                  ),
                ),
                title: Row(
                  children: [
                    Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(
                        color: const Color(0xFF6C63FF),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.school_rounded,
                          color: Colors.white, size: 14),
                    ),
                    const SizedBox(width: 8),
                    const Text("EduManage",
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 17,
                            color: Color(0xFF6C63FF))),
                  ],
                ),
                titleSpacing: 20,
                actions: [
                  IconButton(
                    tooltip: _localStore?.blockedMessage != null
                        ? 'Sync conflict: review'
                        : 'Local sync: ${_localStore?.pendingCount ?? 0} pending',
                    icon: Icon(
                      _localStore?.blockedMessage != null ? Icons.sync_problem
                          : (_localStore?.pendingCount ?? 0) > 0 ? Icons.cloud_upload_outlined
                          : _localStore?.ready == true ? Icons.cloud_done_outlined : Icons.cloud_off,
                      color: _localStore?.blockedMessage != null ? Colors.red : const Color(0xFF6C63FF),
                    ),
                    onPressed: _showSyncStatus,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 16, top: 4),
                    child: _notifButton(cardColor, borderColor, textPrimary),
                  )
                ],
              ),

              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: _stats.asMap().entries.map((entry) {
                          final i = entry.key;
                          final s = entry.value;
                          return Expanded(
                            child: Padding(
                              padding:
                              EdgeInsets.only(left: i == 0 ? 0 : 8),
                              child: _statCard(s, cardColor, borderColor,
                                  textPrimary, textTertiary, isDark),
                            ),
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 20),
                      _todayBanner(),
                      const SizedBox(height: 24),

                      _sectionHeader(
                          "Quick Actions", textPrimary, textSecondary),
                      const SizedBox(height: 12),
                      Row(
                        children: _quickActions.asMap().entries.map((e) {
                          return Expanded(
                            child: Padding(
                              padding: EdgeInsets.only(
                                  left: e.key == 0 ? 0 : 8),
                              child: _quickAction(e.value, cardColor,
                                  borderColor, textSecondary),
                            ),
                          );
                        }).toList(),
                      ),

                      const SizedBox(height: 24),

                      _sectionHeader("Modules", textPrimary, textSecondary),
                      const SizedBox(height: 12),

                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _modules.length,
                        gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                          childAspectRatio: 1.45,
                        ),
                        itemBuilder: (context, index) => _moduleCard(
                            _modules[index],
                            cardColor,
                            borderColor,
                            textPrimary,
                            textTertiary),
                      ),

                      const SizedBox(height: 12),
                      _backupCard(
                          cardColor, borderColor, textPrimary, textTertiary),
                      const SizedBox(height: 32),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _notifButton(
      Color cardColor, Color borderColor, Color textPrimary) {
    return Stack(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(color: borderColor, width: 0.5),
          ),
          child:
          Icon(Icons.notifications_rounded, color: textPrimary, size: 20),
        ),
        Positioned(
          top: 8,
          right: 9,
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: const Color(0xFFDC2626),
              shape: BoxShape.circle,
              border: Border.all(color: cardColor, width: 1.5),
            ),
          ),
        ),
      ],
    );
  }

  Widget _statCard(
      Map<String, dynamic> stat,
      Color cardColor,
      Color borderColor,
      Color textPrimary,
      Color textTertiary,
      bool isDark,
      ) {
    final color = stat["color"] as Color;
    final bgColor =
    isDark ? color.withOpacity(0.15) : stat["bgColor"] as Color;

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: bgColor,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(stat["icon"] as IconData, color: color, size: 17),
          ),
          const SizedBox(height: 10),
          _loadingStats
              ? Container(
            height: 20,
            width: 36,
            decoration: BoxDecoration(
              color: color.withOpacity(0.12),
              borderRadius: BorderRadius.circular(4),
            ),
          )
              : Text(
            stat["value"] as String,
            style: TextStyle(
                color: textPrimary,
                fontWeight: FontWeight.w700,
                fontSize: 20,
                letterSpacing: -0.5),
          ),
          const SizedBox(height: 2),
          Text(stat["label"] as String,
              style: TextStyle(
                  color: textTertiary,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4)),
        ],
      ),
    );
  }

  Widget _todayBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF6C63FF),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text("TODAY'S TASK",
                    style: TextStyle(
                        color: Colors.white60,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 0.8)),
                const SizedBox(height: 5),
                const Text("Mark Attendance",
                    style: TextStyle(
                        color: Colors.white,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3)),
                const SizedBox(height: 14),
                GestureDetector(
                  onTap: () => _navigate(const AttendanceScreen()),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 16, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(50),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: const [
                        Icon(Icons.arrow_forward_rounded,
                            color: Color(0xFF6C63FF), size: 14),
                        SizedBox(width: 6),
                        Text("Start Now",
                            style: TextStyle(
                                color: Color(0xFF6C63FF),
                                fontWeight: FontWeight.w700,
                                fontSize: 13)),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          const Icon(Icons.fact_check_rounded,
              color: Colors.white12, size: 68),
        ],
      ),
    );
  }

  Widget _quickAction(
      Map<String, dynamic> action,
      Color cardColor,
      Color borderColor,
      Color textSecondary,
      ) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        (action["onTap"] as VoidCallback)();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(color: borderColor, width: 0.5),
        ),
        child: Column(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: action["iconBg"] as Color,
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(action["icon"] as IconData,
                  color: action["iconColor"] as Color, size: 19),
            ),
            const SizedBox(height: 8),
            Text(action["label"] as String,
                style: TextStyle(
                    color: textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w600)),
          ],
        ),
      ),
    );
  }

  Widget _moduleCard(
      Map<String, dynamic> m,
      Color cardColor,
      Color borderColor,
      Color textPrimary,
      Color textTertiary,
      ) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        (m["onTap"] as VoidCallback)();
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 0.5),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: m["iconBg"] as Color,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(m["icon"] as IconData,
                  color: m["iconColor"] as Color, size: 19),
            ),
            const Spacer(),
            Text(m["title"] as String,
                style: TextStyle(
                    color: textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2)),
            const SizedBox(height: 2),
            Text(m["subtitle"] as String,
                style: TextStyle(color: textTertiary, fontSize: 11)),
          ],
        ),
      ),
    );
  }

  Widget _backupCard(
      Color cardColor,
      Color borderColor,
      Color textPrimary,
      Color textTertiary,
      ) {
    return GestureDetector(
      onTap: () => _navigate(const BackupScreen()),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 0.5),
        ),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: const Color(0xFFE0F2FE),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.cloud_sync_rounded,
                  color: Color(0xFF0284C7), size: 19),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("Backup",
                      style: TextStyle(
                          color: textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2)),
                  const SizedBox(height: 2),
                  Text("Cloud sync & data export",
                      style: TextStyle(color: textTertiary, fontSize: 11)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: textTertiary, size: 20),
          ],
        ),
      ),
    );
  }

  Widget _sectionHeader(
      String title, Color textPrimary, Color textSecondary) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title,
            style: TextStyle(
                color: textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.2)),
        Text("See all",
            style: TextStyle(
                color: const Color(0xFF6C63FF),
                fontSize: 12,
                fontWeight: FontWeight.w500)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_localStore == null) {
      return Scaffold(body: Center(child: _localError == null
          ? const CircularProgressIndicator()
          : Padding(padding: const EdgeInsets.all(24), child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [Text('Local database could not open: $_localError'),
                TextButton(onPressed: _openLocal, child: const Text('Retry'))],
            ))));
    }
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor =
    isDark ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);
    final cardColor = isDark ? const Color(0xFF1C1C2E) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withOpacity(0.07)
        : const Color(0xFF6C63FF).withOpacity(0.10);
    final textPrimary = isDark ? Colors.white : const Color(0xFF1A1A2E);
    final textSecondary =
    isDark ? Colors.white60 : const Color(0xFF6B7280);
    final textTertiary =
    isDark ? Colors.white30 : const Color(0xFF9CA3AF);

    final pages = [
      _dashboardHome(),
      Scaffold(
        backgroundColor: bgColor,
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: const Color(0xFF6C63FF).withOpacity(0.08),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.analytics_rounded,
                    color: Color(0xFF6C63FF), size: 48),
              ),
              const SizedBox(height: 20),
              Text("Analytics",
                  style: TextStyle(
                      color: textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              Text("Coming Soon",
                  style: TextStyle(color: textSecondary, fontSize: 14)),
            ],
          ),
        ),
      ),
      // ── KEY FIX: always pass onThemeChanged to ProfileScreen ──
      ProfileScreen(
        onThemeChanged: widget.onThemeChanged ?? (_) {},
      ),
    ];

    return Scaffold(
      backgroundColor: bgColor,
      body: pages[selectedIndex],
      bottomNavigationBar:
      _bottomNav(cardColor, borderColor, textPrimary, textTertiary, isDark),
    );
  }

  Widget _bottomNav(
      Color cardColor,
      Color borderColor,
      Color textPrimary,
      Color textTertiary,
      bool isDark,
      ) {
    const accent = Color(0xFF6C63FF);
    final items = [
      {"icon": Icons.home_rounded, "label": "Home"},
      {"icon": Icons.analytics_rounded, "label": "Analytics"},
      {"icon": Icons.person_rounded, "label": "Profile"},
    ];

    return Container(
      decoration: BoxDecoration(
        color: cardColor,
        border: Border(top: BorderSide(color: borderColor, width: 0.5)),
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: List.generate(items.length, (i) {
              final selected = selectedIndex == i;
              return GestureDetector(
                onTap: () => _onNavTap(i),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  padding: EdgeInsets.symmetric(
                      horizontal: selected ? 18 : 12, vertical: 9),
                  decoration: BoxDecoration(
                    color: selected
                        ? accent.withOpacity(0.10)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        items[i]["icon"] as IconData,
                        color: selected ? accent : textTertiary,
                        size: 22,
                      ),
                      if (selected) ...[
                        const SizedBox(width: 6),
                        Text(
                          items[i]["label"] as String,
                          style: const TextStyle(
                            color: accent,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }
}
