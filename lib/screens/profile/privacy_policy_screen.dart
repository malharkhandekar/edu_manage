import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key});

  static const _accent = Color(0xFF6C63FF);
  static const _accentBg = Color(0xFFEEEDFE);

  Color _bg(bool d) => d ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);
  Color _card(bool d) => d ? const Color(0xFF1C1C2E) : Colors.white;
  Color _border(bool d) =>
      d ? Colors.white.withValues(alpha: 0.07) : _accent.withValues(alpha: 0.10);
  Color _textPrimary(bool d) => d ? Colors.white : const Color(0xFF1A1A2E);
  Color _textSecondary(bool d) =>
      d ? Colors.white60 : const Color(0xFF6B7280);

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
                  color: _accentBg, borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.privacy_tip_outlined,
                  color: _accent, size: 17),
            ),
            const SizedBox(width: 10),
            Text('Privacy Policy',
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
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── Header banner ──────────────────────────────
            Container(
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.shield_outlined,
                        color: Colors.white, size: 26),
                  ),
                  const SizedBox(height: 14),
                  const Text('Privacy Policy',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.4)),
                  const SizedBox(height: 4),
                  const Text('Last Updated: May 2026',
                      style: TextStyle(color: Colors.white70, fontSize: 12)),
                  const SizedBox(height: 10),
                  const Text(
                      'Welcome to EduManage. We value your privacy and are committed to protecting your information.',
                      style:
                      TextStyle(color: Colors.white, fontSize: 13, height: 1.5)),
                ],
              ),
            ),

            _section(
              isDark: isDark,
              icon: Icons.info_outline_rounded,
              iconColor: const Color(0xFF7C3AED),
              iconBg: const Color(0xFFEDE9FE),
              title: 'Information We Collect',
              body: 'The App may collect and store the following information:',
              bullets: const [
                'User account information (email address and authentication details)',
                'Student information entered by users',
                'Attendance records',
                'Fee and payment records',
                'Examination marks and results',
                'Coaching/class information',
                'App settings and preferences',
                'Cloud backup data when backup features are used',
              ],
            ),

            _section(
              isDark: isDark,
              icon: Icons.tune_rounded,
              iconColor: const Color(0xFF0891B2),
              iconBg: const Color(0xFFE0F2FE),
              title: 'How We Use Information',
              body: 'We use the collected information to:',
              bullets: const [
                'Provide and maintain app functionality',
                'Manage student records',
                'Generate attendance reports',
                'Track fee collections and dues',
                'Record and analyze examination results',
                'Create PDF reports',
                'Enable WhatsApp and other sharing features',
                'Synchronize and restore data through cloud backup services',
                'Improve app performance and user experience',
              ],
            ),

            _section(
              isDark: isDark,
              icon: Icons.cloud_outlined,
              iconColor: const Color(0xFF059669),
              iconBg: const Color(0xFFD1FAE5),
              title: 'Cloud Backup',
              body:
              'If cloud backup is enabled, your data may be securely stored using third-party cloud services such as Firebase. Backup data is used solely for synchronization, restoration, and data recovery purposes.',
            ),

            _section(
              isDark: isDark,
              icon: Icons.lock_outline_rounded,
              iconColor: _accent,
              iconBg: _accentBg,
              title: 'Data Security',
              body:
              'We implement reasonable security measures to protect your information against unauthorized access, alteration, disclosure, or destruction. However, no internet-based service can guarantee complete security.',
            ),

            _section(
              isDark: isDark,
              icon: Icons.share_outlined,
              iconColor: const Color(0xFFD97706),
              iconBg: const Color(0xFFFEF3C7),
              title: 'Data Sharing',
              body:
              'We do not sell, rent, or trade your personal information.\n\nData may only be shared:',
              bullets: const [
                'When required by law',
                'With trusted service providers necessary for app functionality (such as authentication, cloud storage, and analytics services)',
                'When initiated by the user through export or sharing features',
              ],
            ),

            _section(
              isDark: isDark,
              icon: Icons.extension_outlined,
              iconColor: const Color(0xFF7C3AED),
              iconBg: const Color(0xFFEDE9FE),
              title: 'Third-Party Services',
              body: 'The App may use third-party services including:',
              bullets: const [
                'Firebase Authentication',
                'Firebase Firestore Database',
                'Firebase Cloud Storage',
                'Firebase Analytics',
                'Google Play Services',
              ],
              footer:
              'These services may collect information according to their own privacy policies.',
            ),

            _section(
              isDark: isDark,
              icon: Icons.picture_as_pdf_outlined,
              iconColor: const Color(0xFFDC2626),
              iconBg: const Color(0xFFFEF2F2),
              title: 'PDF Export and Sharing',
              body:
              'The App allows users to generate PDF reports and share them through external applications such as WhatsApp. Shared content is controlled by the user and becomes subject to the privacy practices of the selected third-party application.',
            ),

            _section(
              isDark: isDark,
              icon: Icons.child_care_outlined,
              iconColor: const Color(0xFF059669),
              iconBg: const Color(0xFFD1FAE5),
              title: "Children's Privacy",
              body:
              "The App is intended for educational institutions, coaching centers, teachers, and administrators. We do not knowingly collect personal information directly from children.",
            ),

            _section(
              isDark: isDark,
              icon: Icons.schedule_outlined,
              iconColor: const Color(0xFF0891B2),
              iconBg: const Color(0xFFE0F2FE),
              title: 'Data Retention',
              body: 'Data remains stored until:',
              bullets: const [
                'The user deletes it',
                'The user deletes their account',
                'The user removes cloud backups',
                'Retention is required by applicable law',
              ],
            ),

            _section(
              isDark: isDark,
              icon: Icons.delete_outline_rounded,
              iconColor: const Color(0xFFDC2626),
              iconBg: const Color(0xFFFEF2F2),
              title: 'Account Deletion',
              body:
              'Users may request account deletion through the app settings or by contacting support. Upon deletion, associated account data will be removed, subject to legal and backup retention requirements.',
            ),

            _section(
              isDark: isDark,
              icon: Icons.update_rounded,
              iconColor: const Color(0xFFD97706),
              iconBg: const Color(0xFFFEF3C7),
              title: 'Changes to This Policy',
              body:
              'We may update this Privacy Policy from time to time. Any changes will be posted within the App and/or on the Google Play Store listing.',
            ),

            // ── Contact card ───────────────────────────────
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(18),
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: _card(isDark),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _border(isDark), width: 0.5),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                            color: _accentBg,
                            borderRadius: BorderRadius.circular(11)),
                        child: const Icon(Icons.mail_outline_rounded,
                            color: _accent, size: 20),
                      ),
                      const SizedBox(width: 12),
                      Text('Contact Us',
                          style: TextStyle(
                              color: _textPrimary(isDark),
                              fontWeight: FontWeight.w700,
                              fontSize: 15)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                      'If you have questions regarding this Privacy Policy, please contact us:',
                      style: TextStyle(
                          color: _textSecondary(isDark),
                          fontSize: 13,
                          height: 1.5)),
                  const SizedBox(height: 10),
                  Container(
                    padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    decoration: BoxDecoration(
                      color: _accentBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.email_outlined, color: _accent, size: 16),
                        SizedBox(width: 8),
                        Text('edumanage3@gmail.com',
                            style: TextStyle(
                                color: _accent,
                                fontWeight: FontWeight.w600,
                                fontSize: 13)),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 8),

            // ── Agreement note ─────────────────────────────
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: _accentBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Row(
                children: [
                  Icon(Icons.check_circle_outline_rounded,
                      color: _accent, size: 18),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                        'By using EduManage, you agree to this Privacy Policy.',
                        style: TextStyle(
                            color: _accent,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            height: 1.4)),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section({
    required bool isDark,
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String title,
    required String body,
    List<String>? bullets,
    String? footer,
  }) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: _card(isDark),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: _border(isDark), width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                    color: iconBg, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, color: iconColor, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(title,
                    style: TextStyle(
                        color: _textPrimary(isDark),
                        fontWeight: FontWeight.w700,
                        fontSize: 14)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text(body,
              style: TextStyle(
                  color: _textSecondary(isDark), fontSize: 13, height: 1.6)),
          if (bullets != null) ...[
            const SizedBox(height: 8),
            ...bullets.map(
                  (b) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Container(
                        width: 5,
                        height: 5,
                        decoration: BoxDecoration(
                            color: iconColor, shape: BoxShape.circle),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(b,
                          style: TextStyle(
                              color: _textSecondary(isDark),
                              fontSize: 13,
                              height: 1.5)),
                    ),
                  ],
                ),
              ),
            ),
          ],
          if (footer != null) ...[
            const SizedBox(height: 8),
            Text(footer,
                style: TextStyle(
                    color: _textSecondary(isDark), fontSize: 13, height: 1.6)),
          ],
        ],
      ),
    );
  }
}