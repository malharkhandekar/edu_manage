import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../auth/login_screen.dart';
import '../profile/privacy_policy_screen.dart';
import '../../services/user_services.dart';

class ProfileScreen extends StatefulWidget {
  final Function(bool) onThemeChanged;

  const ProfileScreen({
    super.key,
    required this.onThemeChanged,
  });

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen>
    with SingleTickerProviderStateMixin {
  static const _accent = Color(0xFF6C63FF);
  static const _accentBg = Color(0xFFEEEDFE);
  static const _red = Color(0xFFDC2626);
  static const _green = Color(0xFF059669);

  Color _bg(bool d) => d ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);
  Color _card(bool d) => d ? const Color(0xFF1C1C2E) : Colors.white;
  Color _border(bool d) =>
      d ? Colors.white.withOpacity(0.07) : _accent.withOpacity(0.10);
  Color _textPrimary(bool d) => d ? Colors.white : const Color(0xFF1A1A2E);
  Color _textSecondary(bool d) =>
      d ? Colors.white60 : const Color(0xFF6B7280);
  Color _textTertiary(bool d) => d ? Colors.white30 : const Color(0xFF9CA3AF);

  bool _darkMode = false;
  bool _notificationsOn = true;
  String _coachingName = '';
  bool _loadingName = true;

  late AnimationController _avatarAnim;
  late Animation<double> _avatarScale;

  @override
  void initState() {
    super.initState();

    _avatarAnim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 600),
    );
    _avatarScale = CurvedAnimation(
      parent: _avatarAnim,
      curve: Curves.elasticOut,
    );
    _avatarAnim.forward();

    _loadPrefs();
    _loadCoachingName();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final currentlyDark =
        Theme.of(context).brightness == Brightness.dark;
    if (_darkMode != currentlyDark) {
      setState(() => _darkMode = currentlyDark);
    }
  }

  @override
  void dispose() {
    _avatarAnim.dispose();
    super.dispose();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _notificationsOn = prefs.getBool('notifications') ?? true;
    });
  }

  Future<void> _loadCoachingName() async {
    try {
      final doc = await UserService.userCollection('profile')
          .doc(UserService.uid)
          .get();
      if (!mounted) return;
      if (doc.exists) {
        final name =
        (doc.data() as Map<String, dynamic>?)?['coachingName'] as String?;
        setState(() {
          _coachingName = name?.trim() ?? '';
          _loadingName = false;
        });
        return;
      }
    } catch (_) {}
    if (mounted) setState(() => _loadingName = false);
  }

  Future<void> _saveTheme(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('darkMode', value);
    widget.onThemeChanged(value);
    if (mounted) setState(() => _darkMode = value);
  }

  Future<void> _savePref(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  void _showSuccess(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: _green,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: _red,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // ── Help & Support: open Gmail or show contact sheet ──────
  Future<void> _openSupportEmail() async {
    const supportEmail = 'edumanage3@gmail.com';
    const subject = 'EduManage Support Request';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 1. Try Gmail app directly (most reliable on Android)
    final Uri gmailUri = Uri(
      scheme: 'googlegmail',
      path: '/co',
      queryParameters: {'to': supportEmail, 'subject': subject},
    );

    // 2. Fallback: standard mailto
    final Uri mailtoUri = Uri(
      scheme: 'mailto',
      path: supportEmail,
      queryParameters: {'subject': subject},
    );

    if (await canLaunchUrl(gmailUri)) {
      await launchUrl(gmailUri);
      return;
    }
    if (await canLaunchUrl(mailtoUri)) {
      await launchUrl(mailtoUri);
      return;
    }

    // 3. Last fallback: show bottom sheet with email + copy button
    if (!mounted) return;
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Container(
        decoration: BoxDecoration(
          color: _card(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 36),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: _textTertiary(isDark).withValues(alpha: 0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                      color: _accentBg,
                      borderRadius: BorderRadius.circular(11)),
                  child: const Icon(Icons.support_agent_rounded,
                      color: _accent, size: 22),
                ),
                const SizedBox(width: 12),
                Text('Contact Support',
                    style: TextStyle(
                        color: _textPrimary(isDark),
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Send us an email and we\'ll get back to you as soon as possible.',
              style: TextStyle(
                  color: _textSecondary(isDark), fontSize: 13, height: 1.5),
            ),
            const SizedBox(height: 16),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: isDark
                    ? Colors.white.withValues(alpha: 0.05)
                    : const Color(0xFFF1F0FF),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: _border(isDark), width: 0.5),
              ),
              child: Row(
                children: [
                  const Icon(Icons.email_outlined, color: _accent, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Support Email',
                            style: TextStyle(
                                color: _textSecondary(isDark), fontSize: 11)),
                        const SizedBox(height: 2),
                        const Text(supportEmail,
                            style: TextStyle(
                                color: _accent,
                                fontWeight: FontWeight.w700,
                                fontSize: 14)),
                      ],
                    ),
                  ),
                  GestureDetector(
                    onTap: () {
                      Clipboard.setData(
                          const ClipboardData(text: supportEmail));
                      Navigator.pop(ctx);
                      _showSuccess('Email copied to clipboard!');
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                          color: _accentBg,
                          borderRadius: BorderRadius.circular(8)),
                      child: const Text('Copy',
                          style: TextStyle(
                              color: _accent,
                              fontWeight: FontWeight.w700,
                              fontSize: 12)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: _accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13)),
                  elevation: 0,
                ),
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copy Email & Close',
                    style:
                    TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
                onPressed: () {
                  Clipboard.setData(const ClipboardData(text: supportEmail));
                  Navigator.pop(ctx);
                  _showSuccess('Email copied! Open your mail app and paste.');
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editCoachingName() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final newName = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _CoachingNameSheet(
        isDark: isDark,
        initialName: _coachingName,
        accent: _accent,
        accentBg: _accentBg,
        cardColor: _card(isDark),
        textPrimary: _textPrimary(isDark),
        textSecondary: _textSecondary(isDark),
        textTertiary: _textTertiary(isDark),
      ),
    );

    if (newName == null || newName.isEmpty || !mounted) return;

    try {
      await UserService.userCollection('profile')
          .doc(UserService.uid)
          .set({'coachingName': newName}, SetOptions(merge: true));
      if (!mounted) return;
      setState(() => _coachingName = newName);
      _showSuccess('Coaching name updated!');
    } catch (e) {
      if (!mounted) return;
      _showError('Failed: $e');
    }
  }

  Future<void> _changeEmail() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return;

    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => _ChangeEmailDialog(
        isDark: isDark,
        user: user,
        accent: _accent,
        accentBg: _accentBg,
        cardColor: _card(isDark),
        textPrimary: _textPrimary(isDark),
        textSecondary: _textSecondary(isDark),
      ),
    );

    if (!mounted) return;
    if (result == 'success') {
      _showSuccess(
          'Verification email sent. Please verify to complete the change.');
    } else if (result != null && result.startsWith('error:')) {
      _showError(result.replaceFirst('error:', ''));
    }
  }

  Future<void> _changePassword() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = FirebaseAuth.instance.currentUser;
    if (user?.email == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card(isDark),
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  color: _accentBg,
                  borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.lock_outline_rounded,
                  color: _accent, size: 22),
            ),
            const SizedBox(width: 10),
            Text('Reset Password',
                style: TextStyle(
                    color: _textPrimary(isDark),
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
          ],
        ),
        content: Text(
            'A password reset link will be sent to\n${user!.email}',
            style: TextStyle(
                color: _textSecondary(isDark), fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: TextStyle(color: _textSecondary(isDark))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _accent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Send Link',
                style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );

    if (!mounted) return;
    if (confirmed == true) {
      try {
        await FirebaseAuth.instance
            .sendPasswordResetEmail(email: user!.email!);
        if (!mounted) return;
        _showSuccess('Password reset email sent!');
      } catch (e) {
        if (!mounted) return;
        _showError('Error: $e');
      }
    }
  }

  Future<void> _logout() async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card(isDark),
        shape:
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                  color: const Color(0xFFFEF2F2),
                  borderRadius: BorderRadius.circular(10)),
              child:
              const Icon(Icons.logout_rounded, color: _red, size: 22),
            ),
            const SizedBox(width: 10),
            Text('Logout',
                style: TextStyle(
                    color: _textPrimary(isDark),
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
          ],
        ),
        content: Text('Are you sure you want to logout?',
            style:
            TextStyle(color: _textSecondary(isDark), fontSize: 13)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Cancel',
                style: TextStyle(color: _textSecondary(isDark))),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: _red,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
              elevation: 0,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Logout',
                style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) return;

    await FirebaseAuth.instance.signOut();

    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const LoginScreen()),
          (route) => false,
    );
  }

  Widget _tile({
    required bool isDark,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String title,
    String? subtitle,
    Widget? trailing,
    VoidCallback? onTap,
  }) {
    return GestureDetector(
      onTap: onTap == null
          ? null
          : () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        margin: const EdgeInsets.only(bottom: 10),
        padding:
        const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: _card(isDark),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _border(isDark), width: 0.5),
        ),
        child: Row(
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: TextStyle(
                          color: _textPrimary(isDark),
                          fontWeight: FontWeight.w600,
                          fontSize: 14)),
                  if (subtitle != null) ...[
                    const SizedBox(height: 2),
                    Text(subtitle,
                        style: TextStyle(
                            color: _textSecondary(isDark), fontSize: 11),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                  ],
                ],
              ),
            ),
            trailing ??
                (onTap != null
                    ? Icon(Icons.chevron_right_rounded,
                    color: _textTertiary(isDark), size: 20)
                    : const SizedBox.shrink()),
          ],
        ),
      ),
    );
  }

  Widget _sectionLabel(String text, bool isDark) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 10, top: 6),
    child: Text(text,
        style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: _textTertiary(isDark),
            letterSpacing: 1.1)),
  );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final user = FirebaseAuth.instance.currentUser;
    final email = user?.email ?? 'Teacher';
    final initials = email.isNotEmpty ? email[0].toUpperCase() : 'T';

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
                  color: _accentBg, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.person_rounded,
                  color: _accent, size: 17),
            ),
            const SizedBox(width: 10),
            Text('Profile',
                style: TextStyle(
                    color: _textPrimary(isDark),
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                    letterSpacing: -0.3)),
          ],
        ),
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Avatar banner ──────────────────────────────
            ScaleTransition(
              scale: _avatarScale,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(20),
                margin: const EdgeInsets.only(bottom: 24),
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF6C63FF), Color(0xFF8B85FF)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.25),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: Colors.white.withOpacity(0.4),
                            width: 2),
                      ),
                      child: Center(
                          child: Text(initials,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800))),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(email,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.2),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 4),
                          _loadingName
                              ? Container(
                              height: 14,
                              width: 120,
                              decoration: BoxDecoration(
                                  color: Colors.white24,
                                  borderRadius:
                                  BorderRadius.circular(4)))
                              : Text(
                              _coachingName.isNotEmpty
                                  ? _coachingName
                                  : 'EduManage',
                              style: const TextStyle(
                                  color: Colors.white70, fontSize: 12),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                          const SizedBox(height: 12),
                          GestureDetector(
                            onTap: _editCoachingName,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 5),
                              decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(20)),
                              child: const Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(Icons.edit_rounded,
                                      color: _accent, size: 12),
                                  SizedBox(width: 4),
                                  Text('Edit Name',
                                      style: TextStyle(
                                          color: _accent,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            _sectionLabel('APPEARANCE', isDark),

            _tile(
              isDark: isDark,
              icon: Icons.dark_mode_rounded,
              iconColor: const Color(0xFF7C3AED),
              iconBg: const Color(0xFFEDE9FE),
              title: 'Dark Mode',
              subtitle: _darkMode ? 'Currently on' : 'Currently off',
              trailing: Transform.scale(
                scale: 0.85,
                child: Switch(
                  value: _darkMode,
                  activeColor: _accent,
                  onChanged: (value) {
                    HapticFeedback.lightImpact();
                    _saveTheme(value);
                  },
                ),
              ),
            ),

            _tile(
              isDark: isDark,
              icon: Icons.notifications_rounded,
              iconColor: const Color(0xFFD97706),
              iconBg: const Color(0xFFFEF3C7),
              title: 'Notifications',
              subtitle: _notificationsOn
                  ? 'Push alerts enabled'
                  : 'Push alerts disabled',
              trailing: Transform.scale(
                scale: 0.85,
                child: Switch(
                  value: _notificationsOn,
                  activeColor: _accent,
                  onChanged: (value) {
                    HapticFeedback.lightImpact();
                    setState(() => _notificationsOn = value);
                    _savePref('notifications', value);
                  },
                ),
              ),
            ),

            const SizedBox(height: 8),
            _sectionLabel('ACCOUNT', isDark),

            _tile(
              isDark: isDark,
              icon: Icons.school_rounded,
              iconColor: const Color(0xFF7C3AED),
              iconBg: const Color(0xFFEDE9FE),
              title: 'Coaching Name',
              subtitle: _loadingName
                  ? 'Loading...'
                  : (_coachingName.isNotEmpty
                  ? _coachingName
                  : 'Tap to set name'),
              onTap: _editCoachingName,
            ),

            _tile(
              isDark: isDark,
              icon: Icons.email_outlined,
              iconColor: const Color(0xFF0891B2),
              iconBg: const Color(0xFFE0F2FE),
              title: 'Change Email',
              subtitle: email,
              onTap: _changeEmail,
            ),

            _tile(
              isDark: isDark,
              icon: Icons.lock_outline_rounded,
              iconColor: _accent,
              iconBg: _accentBg,
              title: 'Change Password',
              subtitle: 'Send reset link to your email',
              onTap: _changePassword,
            ),

            const SizedBox(height: 8),
            _sectionLabel('SUPPORT', isDark),

            // ── Help & Support (opens mail app) ────────────
            _tile(
              isDark: isDark,
              icon: Icons.help_outline_rounded,
              iconColor: const Color(0xFFD97706),
              iconBg: const Color(0xFFFEF3C7),
              title: 'Help & Support',
              subtitle: 'edumanage3@gmail.com',
              onTap: _openSupportEmail,
            ),

            _tile(
              isDark: isDark,
              icon: Icons.privacy_tip_outlined,
              iconColor: const Color(0xFF0891B2),
              iconBg: const Color(0xFFE0F2FE),
              title: 'Privacy Policy',
              subtitle: 'Last Updated: May 2026',
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const PrivacyPolicyScreen()),
                );
              },
            ),

            _tile(
              isDark: isDark,
              icon: Icons.info_outline_rounded,
              iconColor: _green,
              iconBg: const Color(0xFFD1FAE5),
              title: 'App Version',
              subtitle: '1.0.0 · EduManage',
            ),

            const SizedBox(height: 24),

            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton(
                onPressed: _logout,
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFFEF2F2),
                  foregroundColor: _red,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                    side: BorderSide(color: _red.withOpacity(0.2), width: 1),
                  ),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.logout_rounded, size: 20),
                    SizedBox(width: 8),
                    Text('Logout',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.3)),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 16),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════
// Coaching name bottom sheet
// ════════════════════════════════════════════════════════════
class _CoachingNameSheet extends StatefulWidget {
  final bool isDark;
  final String initialName;
  final Color accent;
  final Color accentBg;
  final Color cardColor;
  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  const _CoachingNameSheet({
    required this.isDark,
    required this.initialName,
    required this.accent,
    required this.accentBg,
    required this.cardColor,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
  });

  @override
  State<_CoachingNameSheet> createState() => _CoachingNameSheetState();
}

class _CoachingNameSheetState extends State<_CoachingNameSheet> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialName);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset =
        MediaQuery.maybeOf(context)?.viewInsets.bottom ?? 0.0;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Container(
        decoration: BoxDecoration(
          color: widget.cardColor,
          borderRadius:
          const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: widget.textTertiary.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                      color: widget.accentBg,
                      borderRadius: BorderRadius.circular(11)),
                  child:
                  Icon(Icons.school_rounded, color: widget.accent, size: 20),
                ),
                const SizedBox(width: 12),
                Text('Edit Coaching Name',
                    style: TextStyle(
                        color: widget.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 20),
            TextFormField(
              controller: _controller,
              autofocus: true,
              style: TextStyle(color: widget.textPrimary, fontSize: 15),
              decoration: InputDecoration(
                labelText: 'Coaching Name',
                prefixIcon:
                Icon(Icons.school_outlined, color: widget.accent),
                filled: true,
                fillColor: widget.isDark
                    ? Colors.white.withOpacity(0.05)
                    : const Color(0xFFF1F0FF),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide.none),
                focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide:
                    BorderSide(color: widget.accent, width: 1.8)),
                labelStyle: TextStyle(color: widget.textSecondary),
                floatingLabelStyle: TextStyle(color: widget.accent),
              ),
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: widget.accent,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13)),
                  elevation: 0,
                ),
                onPressed: () {
                  final name = _controller.text.trim();
                  if (name.isEmpty) return;
                  Navigator.of(context).pop(name);
                },
                child: const Text('Save',
                    style: TextStyle(
                        fontWeight: FontWeight.w700, fontSize: 15)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ════════════════════════════════════════════════════════════
// Change email dialog
// ════════════════════════════════════════════════════════════
class _ChangeEmailDialog extends StatefulWidget {
  final bool isDark;
  final User user;
  final Color accent;
  final Color accentBg;
  final Color cardColor;
  final Color textPrimary;
  final Color textSecondary;

  const _ChangeEmailDialog({
    required this.isDark,
    required this.user,
    required this.accent,
    required this.accentBg,
    required this.cardColor,
    required this.textPrimary,
    required this.textSecondary,
  });

  @override
  State<_ChangeEmailDialog> createState() => _ChangeEmailDialogState();
}

class _ChangeEmailDialogState extends State<_ChangeEmailDialog> {
  final _passwordCtrl = TextEditingController();
  final _newEmailCtrl = TextEditingController();
  bool _saving = false;
  bool _obscure = true;

  @override
  void dispose() {
    _passwordCtrl.dispose();
    _newEmailCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: widget.cardColor,
      shape:
      RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      title: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
                color: widget.accentBg,
                borderRadius: BorderRadius.circular(10)),
            child: Icon(Icons.email_outlined, color: widget.accent, size: 22),
          ),
          const SizedBox(width: 10),
          Text('Change Email',
              style: TextStyle(
                  color: widget.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700)),
        ],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('Enter your current password and new email address.',
              style: TextStyle(color: widget.textSecondary, fontSize: 12)),
          const SizedBox(height: 16),
          TextField(
            controller: _passwordCtrl,
            obscureText: _obscure,
            style: TextStyle(color: widget.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              labelText: 'Current Password',
              prefixIcon: Icon(Icons.lock_outline_rounded,
                  color: widget.accent, size: 20),
              suffixIcon: IconButton(
                icon: Icon(
                    _obscure
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined,
                    color: widget.accent,
                    size: 18),
                onPressed: () => setState(() => _obscure = !_obscure),
              ),
              filled: true,
              fillColor: widget.isDark
                  ? Colors.white.withOpacity(0.05)
                  : const Color(0xFFF1F0FF),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide:
                  BorderSide(color: widget.accent, width: 1.5)),
              labelStyle: TextStyle(color: widget.textSecondary),
              floatingLabelStyle: TextStyle(color: widget.accent),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 12),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newEmailCtrl,
            keyboardType: TextInputType.emailAddress,
            style: TextStyle(color: widget.textPrimary, fontSize: 14),
            decoration: InputDecoration(
              labelText: 'New Email Address',
              prefixIcon: Icon(Icons.alternate_email_rounded,
                  color: widget.accent, size: 20),
              filled: true,
              fillColor: widget.isDark
                  ? Colors.white.withOpacity(0.05)
                  : const Color(0xFFF1F0FF),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide: BorderSide.none),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                  borderSide:
                  BorderSide(color: widget.accent, width: 1.5)),
              labelStyle: TextStyle(color: widget.textSecondary),
              floatingLabelStyle: TextStyle(color: widget.accent),
              contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14, vertical: 12),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child:
          Text('Cancel', style: TextStyle(color: widget.textSecondary)),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: widget.accent,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10)),
            elevation: 0,
          ),
          onPressed: _saving
              ? null
              : () async {
            final pwd = _passwordCtrl.text.trim();
            final newEmail = _newEmailCtrl.text.trim();
            if (pwd.isEmpty || newEmail.isEmpty) return;
            if (!mounted) return;
            setState(() => _saving = true);
            try {
              final credential = EmailAuthProvider.credential(
                  email: widget.user.email!, password: pwd);
              await widget.user
                  .reauthenticateWithCredential(credential);
              if (!mounted) return;
              await widget.user.verifyBeforeUpdateEmail(newEmail);
              if (!mounted) return;
              Navigator.of(context).pop('success');
            } on FirebaseAuthException catch (e) {
              if (!mounted) return;
              Navigator.of(context)
                  .pop('error:${e.message ?? "Update failed"}');
            } catch (e) {
              if (!mounted) return;
              Navigator.of(context).pop('error:$e');
            }
          },
          child: _saving
              ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white))
              : const Text('Update',
              style: TextStyle(fontWeight: FontWeight.w600)),
        ),
      ],
    );
  }
}