import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';
import 'package:intl/intl.dart';

import 'add_student_screen.dart';
import 'edit_student_screen.dart';
import '../../services/user_services.dart';
import '../../local/hive_service.dart';

// ─────────────────────────────────────────────────────────────
//  DEPENDENCIES  (add to pubspec.yaml)
//  pdf: ^3.10.8
//  path_provider: ^2.1.2
//  share_plus: ^7.2.2
//  intl: ^0.19.0
// ─────────────────────────────────────────────────────────────

class StudentListScreen extends StatefulWidget {
  const StudentListScreen({super.key});

  @override
  State<StudentListScreen> createState() => _StudentListScreenState();
}

class _StudentListScreenState extends State<StudentListScreen>
    with SingleTickerProviderStateMixin {
  // ── Dashboard color palette ──────────────────────────────
  static const _accent = Color(0xFF6C63FF);
  static const _accentBg = Color(0xFFEEEDFE);
  static const _green = Color(0xFF059669);
  static const _red = Color(0xFFDC2626);

  bool _exporting = false;
  late AnimationController _fabAnim;

  @override
  void initState() {
    super.initState();
    _fabAnim = AnimationController(
        vsync: this, duration: const Duration(milliseconds: 400));
    _fabAnim.forward();
  }

  @override
  void dispose() {
    _fabAnim.dispose();
    super.dispose();
  }

  // ── Colors resolved from theme ───────────────────────────
  Color _bg(bool dark) => dark ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);
  Color _card(bool dark) => dark ? const Color(0xFF1C1C2E) : Colors.white;
  Color _border(bool dark) => dark
      ? Colors.white.withOpacity(0.07)
      : _accent.withOpacity(0.10);
  Color _textPrimary(bool dark) => dark ? Colors.white : const Color(0xFF1A1A2E);
  Color _textSecondary(bool dark) => dark ? Colors.white60 : const Color(0xFF6B7280);
  Color _textTertiary(bool dark) => dark ? Colors.white30 : const Color(0xFF9CA3AF);

  // ════════════════════════════════════════════════════════
  //  PDF GENERATION
  // ════════════════════════════════════════════════════════
  Future<File?> _generatePdf(
      Map<String, List<LocalDocument>> grouped,
      List<String> sortedKeys,
      String coachingName,
      ) async {
    final pdf = pw.Document();
    final dateStr = DateFormat('dd MMM yyyy').format(DateTime.now());
    final timeStr = DateFormat('hh:mm a').format(DateTime.now());

    // Count totals
    int totalStudents = 0;
    for (final k in sortedKeys) {
      totalStudents += grouped[k]!.length;
    }

    // ── Accent color in PDF ──────────────────────────────
    const accentPdf = PdfColor.fromInt(0xFF6C63FF);
    const accentBgPdf = PdfColor.fromInt(0xFFEEEDFE);
    const redPdf = PdfColor.fromInt(0xFFDC2626);
    const greyPdf = PdfColor.fromInt(0xFF6B7280);
    const lightGreyPdf = PdfColor.fromInt(0xFFE5E7EB);
    const whitePdf = PdfColors.white;

    for (int pageIndex = 0; pageIndex < sortedKeys.length; pageIndex++) {
      final className = sortedKeys[pageIndex];
      final students = grouped[className]!;

      pdf.addPage(
        pw.MultiPage(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(32),
          header: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              // ── Header bar ──────────────────────────────
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                decoration: pw.BoxDecoration(
                  color: accentPdf,
                  borderRadius: pw.BorderRadius.circular(10),
                ),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          coachingName,
                          style: pw.TextStyle(
                            color: whitePdf,
                            fontSize: 16,
                            fontWeight: pw.FontWeight.bold,
                          ),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Text(
                          'Student List Report',
                          style: const pw.TextStyle(
                            color: PdfColor.fromInt(0xCCFFFFFF),
                            fontSize: 10,
                          ),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.end,
                      children: [
                        pw.Text(
                          dateStr,
                          style: const pw.TextStyle(color: whitePdf, fontSize: 10),
                        ),
                        pw.Text(
                          timeStr,
                          style: const pw.TextStyle(
                            color: PdfColor.fromInt(0xCCFFFFFF),
                            fontSize: 9,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              pw.SizedBox(height: 14),

              // ── Class badge + count ─────────────────────
              pw.Row(
                children: [
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: pw.BoxDecoration(
                      color: accentBgPdf,
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(color: accentPdf, width: 0.5),
                    ),
                    child: pw.Text(
                      'Class: $className',
                      style: pw.TextStyle(
                        color: accentPdf,
                        fontSize: 12,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                  pw.SizedBox(width: 8),
                  pw.Container(
                    padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: pw.BoxDecoration(
                      color: PdfColor.fromInt(0xFFECFDF5),
                      borderRadius: pw.BorderRadius.circular(8),
                    ),
                    child: pw.Text(
                      '${students.length} students',
                      style: pw.TextStyle(
                        color: PdfColor.fromInt(0xFF059669),
                        fontSize: 11,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  ),
                  pw.Spacer(),
                  pw.Text(
                    'Page ${pageIndex + 1} of ${sortedKeys.length}',
                    style: const pw.TextStyle(color: greyPdf, fontSize: 9),
                  ),
                ],
              ),
              pw.SizedBox(height: 10),
            ],
          ),

          build: (context) => [
            // ── Table ─────────────────────────────────────
            pw.Table(
              border: pw.TableBorder.all(color: lightGreyPdf, width: 0.5),
              columnWidths: {
                0: const pw.FixedColumnWidth(32),  // #
                1: const pw.FlexColumnWidth(2.5),  // Name
                2: const pw.FlexColumnWidth(1),    // Roll
                3: const pw.FlexColumnWidth(2),    // Parent
                4: const pw.FlexColumnWidth(2),    // Phone
              },
              children: [
                // Header row
                pw.TableRow(
                  decoration: const pw.BoxDecoration(color: accentPdf),
                  children: [
                    _tableHeader('Sr No'),
                    _tableHeader('Student Name'),
                    _tableHeader('Roll No.'),
                    _tableHeader("Parent's Name"),
                    _tableHeader('Phone'),
                  ],
                ),

                // Data rows
                ...students.asMap().entries.map((entry) {
                  final i = entry.key;
                  final s = entry.value.data() as Map<String, dynamic>;
                  final isEven = i % 2 == 0;

                  return pw.TableRow(
                    decoration: pw.BoxDecoration(
                      color: isEven
                          ? PdfColors.white
                          : PdfColor.fromInt(0xFFF9F9FF),
                    ),
                    children: [
                      _tableCell('${i + 1}', center: true),
                      _tableCell(s['name']?.toString() ?? '—', bold: true),
                      _tableCell(s['roll']?.toString() ?? '—', center: true),
                      _tableCell(s['parent']?.toString() ?? '—'),
                      _tableCell(s['phone']?.toString() ?? '—'),
                    ],
                  );
                }),
              ],
            ),
          ],

          footer: (context) => pw.Padding(
            padding: const pw.EdgeInsets.only(top: 8),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  'Total Students: $totalStudents',
                  style: pw.TextStyle(
                    color: accentPdf,
                    fontSize: 9,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
                pw.Text(
                  'Generated by EduManage',
                  style: const pw.TextStyle(color: greyPdf, fontSize: 9),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final dir = await getTemporaryDirectory();
    final filePath =
        '${dir.path}/students_${DateTime.now().millisecondsSinceEpoch}.pdf';
    final file = File(filePath);
    await file.writeAsBytes(await pdf.save());
    return file;
  }

  // ── PDF table helpers ────────────────────────────────────
  pw.Widget _tableHeader(String text) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        color: PdfColors.white,
        fontWeight: pw.FontWeight.bold,
        fontSize: 10,
      ),
    ),
  );

  pw.Widget _tableCell(String text,
      {bool bold = false, bool center = false}) =>
      pw.Padding(
        padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: pw.Text(
          text,
          textAlign: center ? pw.TextAlign.center : pw.TextAlign.left,
          style: pw.TextStyle(
            fontSize: 10,
            fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal,
            color: const PdfColor.fromInt(0xFF1A1A2E),
          ),
        ),
      );

  // ════════════════════════════════════════════════════════
  //  EXPORT + SHARE FLOW
  // ════════════════════════════════════════════════════════
  Future<void> _exportAndShare(
      Map<String, List<LocalDocument>> grouped,
      List<String> sortedKeys,
      ) async {
    // Fetch coaching name
    String coachingName = 'My Coaching';
    try {
      final doc = await UserService.userCollection('profile')
          .doc(UserService.uid)
          .get();
      if (doc.exists) {
        final n =
        (doc.data() as Map<String, dynamic>?)?['coachingName'] as String?;
        if (n != null && n.trim().isNotEmpty) coachingName = n.trim();
      }
    } catch (_) {}

    setState(() => _exporting = true);
    try {
      final file = await _generatePdf(grouped, sortedKeys, coachingName);
      if (file == null) throw Exception('PDF generation failed');

      if (!mounted) return;
      _showShareSheet(file);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Export failed: $e'),
            backgroundColor: _red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _showShareSheet(File pdfFile) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (_) => Container(
        decoration: BoxDecoration(
          color: _card(isDark),
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Pill
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: _textTertiary(isDark).withOpacity(0.3),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 20),

            // Title
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _accentBg,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: const Icon(Icons.picture_as_pdf_rounded,
                      color: _accent, size: 20),
                ),
                const SizedBox(width: 12),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('PDF Ready',
                        style: TextStyle(
                            color: _textPrimary(isDark),
                            fontWeight: FontWeight.w700,
                            fontSize: 16)),
                    Text('Choose how to share',
                        style: TextStyle(
                            color: _textSecondary(isDark), fontSize: 12)),
                  ],
                ),
              ],
            ),

            const SizedBox(height: 24),

            // WhatsApp button
            _shareButton(
              icon: Icons.chat_rounded,
              iconColor: const Color(0xFF25D366),
              iconBg: const Color(0xFFDCFCE7),
              label: 'Share on WhatsApp',
              sublabel: 'Open directly in WhatsApp',
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                await Share.shareXFiles(
                  [XFile(pdfFile.path)],
                  text: '📋 Student List\nShared via EduManage',
                  sharePositionOrigin: const Rect.fromLTWH(0, 0, 100, 100),
                );
              },
            ),

            const SizedBox(height: 10),

            // General share button
            _shareButton(
              icon: Icons.share_rounded,
              iconColor: _accent,
              iconBg: _accentBg,
              label: 'Share via...',
              sublabel: 'Email, Drive, Messages & more',
              isDark: isDark,
              onTap: () async {
                Navigator.pop(context);
                await Share.shareXFiles(
                  [XFile(pdfFile.path)],
                  subject: 'Student List PDF',
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _shareButton({
    required IconData icon,
    required Color iconColor,
    required Color iconBg,
    required String label,
    required String sublabel,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        decoration: BoxDecoration(
          color: isDark ? const Color(0xFF252538) : const Color(0xFFF9F9FF),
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
                borderRadius: BorderRadius.circular(11),
              ),
              child: Icon(icon, color: iconColor, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label,
                      style: TextStyle(
                          color: _textPrimary(isDark),
                          fontWeight: FontWeight.w600,
                          fontSize: 14)),
                  const SizedBox(height: 1),
                  Text(sublabel,
                      style: TextStyle(
                          color: _textSecondary(isDark), fontSize: 11)),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded,
                color: _textTertiary(isDark), size: 20),
          ],
        ),
      ),
    );
  }

  // ── Delete dialog ────────────────────────────────────────
  Future<void> _deleteStudent(String id) async {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: _card(isDark),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF2F2),
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.delete_outline_rounded,
                  color: _red, size: 22),
            ),
            const SizedBox(width: 10),
            Text('Delete Student',
                style: TextStyle(
                    color: _textPrimary(isDark),
                    fontSize: 16,
                    fontWeight: FontWeight.w700)),
          ],
        ),
        content: Text(
          'This action cannot be undone. Are you sure you want to delete this student?',
          style: TextStyle(color: _textSecondary(isDark), fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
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
            onPressed: () async {
              Navigator.of(ctx).pop();
              try {
                await HiveService.current.deleteStudent(id);
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Deleted locally. Pending sync.')));
              } catch (e) {
                if (mounted) ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('Unable to delete: $e')));
              }
            },
            child: const Text('Delete',
                style: TextStyle(fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }

  // ════════════════════════════════════════════════════════
  //  BUILD
  // ════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: _bg(isDark),

      // ── App Bar ────────────────────────────────────────
      appBar: AppBar(
        backgroundColor: _bg(isDark),
        elevation: 0,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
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
                color: _accentBg,
                borderRadius: BorderRadius.circular(10),
              ),
              child: const Icon(Icons.people_alt_rounded,
                  color: _accent, size: 17),
            ),
            const SizedBox(width: 10),
            Text(
              'Students',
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
          // Count badge
          StreamBuilder<LocalSnapshot>(
            stream: HiveService.collection('students').snapshots(),
            builder: (_, snap) {
              final count = snap.data?.docs.length ?? 0;
              return Container(
                margin: const EdgeInsets.only(right: 8),
                padding:
                const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: _accentBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Text(
                  '$count',
                  style: const TextStyle(
                      color: _accent,
                      fontWeight: FontWeight.w700,
                      fontSize: 13),
                ),
              );
            },
          ),
        ],
      ),

      // ── FAB: Add Student ──────────────────────────────
      floatingActionButton: ScaleTransition(
        scale: CurvedAnimation(
          parent: _fabAnim,
          curve: Curves.elasticOut,
        ),
        child: FloatingActionButton.extended(
          backgroundColor: _accent,
          foregroundColor: Colors.white,
          elevation: 4,
          icon: const Icon(Icons.person_add_rounded, size: 20),
          label: const Text('Add Student',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          onPressed: () {
            HapticFeedback.lightImpact();
            Navigator.push(
              context,
              MaterialPageRoute(
                  builder: (_) => const AddStudentScreen()),
            );
          },
        ),
      ),

      // ── Body ──────────────────────────────────────────
      body: StreamBuilder<LocalSnapshot>(
        stream: HiveService.collection('students').snapshots(),
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: const BoxDecoration(
                      color: Color(0xFFFEF2F2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.error_outline_rounded,
                        color: _red, size: 40),
                  ),
                  const SizedBox(height: 12),
                  Text('Something went wrong',
                      style: TextStyle(
                          color: _textPrimary(isDark),
                          fontWeight: FontWeight.w600)),
                ],
              ),
            );
          }

          if (!snapshot.hasData) {
            return const Center(
              child: CircularProgressIndicator(color: _accent),
            );
          }

          final students = snapshot.data!.docs;

          if (students.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(28),
                    decoration: const BoxDecoration(
                      color: _accentBg,
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.people_outline_rounded,
                        size: 56, color: _accent),
                  ),
                  const SizedBox(height: 18),
                  Text('No students yet',
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: _textPrimary(isDark),
                          letterSpacing: -0.3)),
                  const SizedBox(height: 6),
                  Text('Tap the button below to add one',
                      style: TextStyle(
                          fontSize: 14,
                          color: _textSecondary(isDark))),
                ],
              ),
            );
          }

          // ── Group by class ───────────────────────────
          final Map<String, List<LocalDocument>> grouped = {};
          for (final s in students) {
            final cls = s['class']?.toString() ?? 'Unknown';
            grouped.putIfAbsent(cls, () => []);
            grouped[cls]!.add(s);
          }

          // FIX: sort classes ascending by number (Class 1 → Class 10)
          final sortedKeys = grouped.keys.toList()
            ..sort((a, b) {
              final aNum =
                  int.tryParse(a.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
              final bNum =
                  int.tryParse(b.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
              return aNum.compareTo(bNum);
            });

          // FIX: sort students within each class by roll number ascending
          for (final k in sortedKeys) {
            grouped[k]!.sort((a, b) {
              final rollA =
                  int.tryParse(a['roll']?.toString() ?? '') ?? 9999;
              final rollB =
                  int.tryParse(b['roll']?.toString() ?? '') ?? 9999;
              return rollA.compareTo(rollB);
            });
          }

          return CustomScrollView(
            physics: const BouncingScrollPhysics(),
            slivers: [
              // ── PDF Export Banner ─────────────────────
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                  child: GestureDetector(
                    onTap: _exporting
                        ? null
                        : () => _exportAndShare(grouped, sortedKeys),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          colors: [
                            Color(0xFF6C63FF),
                            Color(0xFF8B85FF),
                          ],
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
                              color: Colors.white.withOpacity(0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: _exporting
                                ? const Padding(
                              padding: EdgeInsets.all(10),
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2.5,
                              ),
                            )
                                : const Icon(
                                Icons.picture_as_pdf_rounded,
                                color: Colors.white,
                                size: 22),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _exporting
                                      ? 'Generating PDF...'
                                      : 'Export Student List',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      letterSpacing: -0.2),
                                ),
                                const SizedBox(height: 2),
                                const Text(
                                  'Download PDF · Share on WhatsApp',
                                  style: TextStyle(
                                      color: Colors.white70,
                                      fontSize: 11),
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
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.download_rounded,
                                    color: _accent, size: 13),
                                SizedBox(width: 4),
                                Text('Export',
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
                  ),
                ),
              ),

              // ── Student list ──────────────────────────
              SliverList(
                delegate: SliverChildBuilderDelegate(
                      (context, classIdx) {
                    final className = sortedKeys[classIdx];
                    final classStudents = grouped[className]!;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Class header pill
                        Padding(
                          padding:
                          const EdgeInsets.fromLTRB(16, 20, 16, 8),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: _accent,
                                  borderRadius:
                                  BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.class_rounded,
                                        color: Colors.white, size: 14),
                                    const SizedBox(width: 6),
                                    Text(
                                      className,
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 7, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: Colors.white24,
                                        borderRadius:
                                        BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        '${classStudents.length}',
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Student cards
                        ...classStudents.map((student) {
                          final data =
                          student.data() as Map<String, dynamic>;
                          final name =
                              data['name']?.toString() ?? '?';
                          final roll =
                              data['roll']?.toString() ?? '—';
                          final parent =
                              data['parent']?.toString() ?? '';
                          final phone =
                              data['phone']?.toString() ?? '';

                          return Container(
                            margin: const EdgeInsets.symmetric(
                                horizontal: 16, vertical: 5),
                            decoration: BoxDecoration(
                              color: _card(isDark),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: _border(isDark), width: 0.5),
                            ),
                            child: ListTile(
                              contentPadding:
                              const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                              leading: Container(
                                width: 44,
                                height: 44,
                                decoration: BoxDecoration(
                                  color: _accentBg,
                                  borderRadius:
                                  BorderRadius.circular(12),
                                ),
                                child: Center(
                                  child: Text(
                                    name.isNotEmpty
                                        ? name[0].toUpperCase()
                                        : '?',
                                    style: const TextStyle(
                                      color: _accent,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 18,
                                    ),
                                  ),
                                ),
                              ),
                              title: Text(
                                name,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 14,
                                  color: _textPrimary(isDark),
                                  letterSpacing: -0.1,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment:
                                CrossAxisAlignment.start,
                                children: [
                                  const SizedBox(height: 3),
                                  Row(
                                    children: [
                                      Icon(Icons.tag_rounded,
                                          size: 11,
                                          color: _textTertiary(isDark)),
                                      const SizedBox(width: 3),
                                      Text(
                                        'Roll: $roll',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color:
                                          _textSecondary(isDark),
                                        ),
                                      ),
                                      if (phone.isNotEmpty) ...[
                                        const SizedBox(width: 10),
                                        Icon(Icons.phone_rounded,
                                            size: 11,
                                            color:
                                            _textTertiary(isDark)),
                                        const SizedBox(width: 3),
                                        Text(phone,
                                            style: TextStyle(
                                                fontSize: 11,
                                                color: _textSecondary(
                                                    isDark))),
                                      ],
                                    ],
                                  ),
                                  if (parent.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Row(
                                      children: [
                                        Icon(
                                          Icons
                                              .supervisor_account_outlined,
                                          size: 11,
                                          color: _textTertiary(isDark),
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          parent,
                                          style: TextStyle(
                                              fontSize: 11,
                                              color: _textSecondary(
                                                  isDark)),
                                        ),
                                      ],
                                    ),
                                  ],
                                ],
                              ),
                              trailing: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Edit
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFEFF6FF),
                                      borderRadius:
                                      BorderRadius.circular(9),
                                    ),
                                    child: IconButton(
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(
                                          Icons.edit_outlined,
                                          color: Color(0xFF2563EB),
                                          size: 17),
                                      onPressed: () {
                                        HapticFeedback.lightImpact();
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) =>
                                                EditStudentScreen(
                                                  id: student.id,
                                                  student: data,
                                                ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  // Delete
                                  Container(
                                    width: 36,
                                    height: 36,
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFFEF2F2),
                                      borderRadius:
                                      BorderRadius.circular(9),
                                    ),
                                    child: IconButton(
                                      padding: EdgeInsets.zero,
                                      icon: const Icon(
                                          Icons.delete_outline_rounded,
                                          color: _red,
                                          size: 17),
                                      onPressed: () =>
                                          _deleteStudent(student.id),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    );
                  },
                  childCount: sortedKeys.length,
                ),
              ),

              const SliverToBoxAdapter(
                  child: SizedBox(height: 100)),
            ],
          );
        },
      ),
    );
  }
}
