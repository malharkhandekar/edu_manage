import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../services/user_services.dart';
import '../../local/hive_service.dart';

const _kClasses = [
  'Class 1','Class 2','Class 3','Class 4','Class 5',
  'Class 6','Class 7','Class 8','Class 9','Class 10',
];
const _kSubjects = [
  'English','Math','Science','Computer','Sanskrit',
];
const _kGrades = [
  (min: 90, label: 'A+', color: Color(0xFF059669)),
  (min: 80, label: 'A',  color: Color(0xFF059669)),
  (min: 70, label: 'B+', color: Color(0xFF6C63FF)),
  (min: 60, label: 'B',  color: Color(0xFF6C63FF)),
  (min: 50, label: 'C',  color: Color(0xFFD97706)),
  (min: 35, label: 'D',  color: Color(0xFFDC2626)),
  (min: 0,  label: 'F',  color: Color(0xFFDC2626)),
];

const _cAccent  = Color(0xFF6C63FF);
const _cGreen   = Color(0xFF059669);
const _cRed     = Color(0xFFDC2626);
const _cAmber   = Color(0xFFD97706);
const _cWAGreen = Color(0xFF25D366);

({String label, Color color}) _grade(int marks, int total) {
  if (total == 0) return (label: '-', color: Colors.grey);
  final pct = (marks / total) * 100;
  for (final g in _kGrades) {
    if (pct >= g.min) return (label: g.label, color: g.color);
  }
  return (label: 'F', color: _cRed);
}

Color _pctColor(double pct) {
  if (pct >= 75) return _cGreen;
  if (pct >= 50) return _cAmber;
  return _cRed;
}

// Resolve current student details without modifying historical exam records.
Map<String, dynamic> _currentStudentDetails(
    Map<String, dynamic> record, Map<String, Map<String, dynamic>> students) {
  final result = Map<String, dynamic>.of(record);
  final student = students[record['studentId']?.toString()];
  if (student != null) {
    result['studentName'] = student['name']?.toString() ?? record['studentName'];
    // Preserve the exam's original roll number if the student changed class.
    if (student['class'] == record['class']) {
      result['studentRoll'] = student['roll'] ?? record['studentRoll'];
    }
    result['phone'] = (student['phone'] ?? student['parentPhone'] ?? '').toString();
  } else {
    // Keep historical marks, but never message a stale contact.
    result['phone'] = '';
  }
  return result;
}

class MarksScreen extends StatefulWidget {
  const MarksScreen({super.key});
  @override
  State<MarksScreen> createState() => _MarksScreenState();
}

class _MarksScreenState extends State<MarksScreen>
    with SingleTickerProviderStateMixin {

  late TabController _tabs;
  String _cls      = 'Class 1';
  String _subject  = 'Math';
  String _examName = '';
  int    _totalMarks = 100;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  Future<void> _saveAllMarks(
      List<LocalDocument> students,
      Map<String, TextEditingController> controllers,
      ) async {
    if (_examName.trim().isEmpty) {
      _snack('Please enter an exam name', isError: true);
      return;
    }
    int saved = 0;
    final records = <String, LocalRecord>{};
    for (final s in students) {
      final txt = controllers[s.id]?.text.trim() ?? '';
      if (txt.isEmpty) continue;
      final marks = int.tryParse(txt);
      if (marks == null || marks < 0 || marks > _totalMarks) continue;
      final docId = '${UserService.uid}_${s.id}_${_cls}_${_subject}_${_examName.trim()}'
          .replaceAll(' ', '_');
      if (docId.contains('/')) {
        _snack('Exam name cannot contain a slash.', isError: true);
        return;
      }
      records[docId] = {
          'studentId'   : s.id,
          'studentName' : s['name'] ?? '',
          // FIX: store roll number so Results tab can sort by it
          'studentRoll' : s['roll'] ?? '',
          'phone'       : s['phone'] ?? s['parentPhone'] ?? '',
          'class'       : _cls,
          'subject'     : _subject,
          'examName'    : _examName.trim(),
          'marks'       : marks,
          'totalMarks'  : _totalMarks,
          'percentage'  : (marks / _totalMarks * 100).round(),
          'date'        : Timestamp.now(),
          'userId'      : UserService.uid,
        };
      saved++;
    }
    try {
      await HiveService.current.saveRecords("marks", records);
      _snack('Saved locally for $saved students ✅ — pending sync');
    } catch (e) {
      _snack('Error saving: $e', isError: true);
    }
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: isError ? _cRed : _cGreen,
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ));
  }

  // ── Build PDF document (shared between print & share) ──
  Future<pw.Document> _buildPdfDocument(List<Map<String, dynamic>> results) async {
    final doc = pw.Document();
    final avg = results.isEmpty
        ? 0.0
        : results.map((r) => (r['percentage'] as int)).reduce((a, b) => a + b) /
        results.length;
    final pass = results.where((r) => (r['percentage'] as int) >= 35).length;

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromHex('#6C63FF'),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('Marks Report',
                  style: pw.TextStyle(
                      fontSize: 20,
                      fontWeight: pw.FontWeight.bold,
                      color: PdfColors.white)),
              pw.SizedBox(height: 4),
              pw.Text('$_cls  •  $_subject  •  $_examName',
                  style: pw.TextStyle(
                      color: PdfColor.fromInt(0xCCFFFFFF), fontSize: 11)),
              pw.Text(
                  'Generated: ${DateFormat('dd MMM yyyy').format(DateTime.now())}',
                  style: pw.TextStyle(
                      color: PdfColor.fromInt(0xCCFFFFFF), fontSize: 9)),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Row(children: [
          _pBox('Students', '${results.length}', PdfColor.fromHex('#6C63FF')),
          pw.SizedBox(width: 6),
          _pBox('Avg %', '${avg.toStringAsFixed(1)}%',
              PdfColor.fromHex('#059669')),
          pw.SizedBox(width: 6),
          _pBox('Pass', '$pass', PdfColor.fromHex('#059669')),
          pw.SizedBox(width: 6),
          _pBox('Fail', '${results.length - pass}',
              PdfColor.fromHex('#DC2626')),
        ]),
        pw.SizedBox(height: 16),
        pw.TableHelper.fromTextArray(
          headers: ['#', 'Name', 'Marks', '%', 'Grade', 'Status'],
          data: results.asMap().entries.map((e) {
            final r   = e.value;
            final pct = r['percentage'] as int;
            return [
              '${e.key + 1}',
              r['studentName'],
              '${r["marks"]}/${r["totalMarks"]}',
              '$pct%',
              _gradeLabel(pct),
              pct >= 35 ? 'Pass' : 'Fail',
            ];
          }).toList(),
          headerStyle:
          pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
          cellStyle: const pw.TextStyle(fontSize: 9),
          border: pw.TableBorder.all(color: PdfColors.grey300, width: 0.5),
          headerDecoration:
          pw.BoxDecoration(color: PdfColor.fromHex('#EEEDFE')),
        ),
      ],
    ));

    return doc;
  }

  // ── Print PDF ───────────────────────────────────────────
  Future<void> _generatePdf(List<Map<String, dynamic>> results) async {
    final doc = await _buildPdfDocument(results);
    await Printing.layoutPdf(
      onLayout: (_) async => doc.save(),
      name: 'Marks_${_cls}_${_subject}_$_examName.pdf',
    );
  }

  // ── Share PDF via WhatsApp ──────────────────────────────
  Future<void> _sharePdfViaWhatsApp(List<Map<String, dynamic>> results) async {
    try {
      final doc   = await _buildPdfDocument(results);
      final bytes = await doc.save();

      final tempDir  = await getTemporaryDirectory();
      final fileName =
          'Marks_${_cls}_${_subject}_${_examName.replaceAll(' ', '_')}.pdf';
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsBytes(bytes);

      final result = await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf')],
        text: 'Marks Report — $_cls  •  $_subject  •  $_examName',
        subject: 'Marks Report',
      );

      if (mounted && result.status == ShareResultStatus.dismissed) {
        _snack('Share cancelled');
      }
    } catch (e) {
      if (mounted) _snack('Share error: $e', isError: true);
    }
  }

  String _gradeLabel(int pct) {
    for (final g in _kGrades) if (pct >= g.min) return g.label;
    return 'F';
  }

  pw.Widget _pBox(String l, String v, PdfColor c) => pw.Expanded(
    child: pw.Container(
      padding: const pw.EdgeInsets.all(8),
      decoration: pw.BoxDecoration(
          color: c, borderRadius: pw.BorderRadius.circular(6)),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(l,
              style: pw.TextStyle(color: PdfColors.white, fontSize: 8)),
          pw.SizedBox(height: 2),
          pw.Text(v,
              style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isDark      = Theme.of(context).brightness == Brightness.dark;
    final bgColor     = isDark ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);
    final cardColor   = isDark ? const Color(0xFF1C1C2E) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withOpacity(0.07)
        : const Color(0xFF6C63FF).withOpacity(0.10);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: _cAccent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        title: const Text('Marks',
            style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 17,
                letterSpacing: -0.3)),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          tabs: const [
            Tab(icon: Icon(Icons.edit_note_rounded,  size: 18), text: 'Enter'),
            Tab(icon: Icon(Icons.history_rounded,    size: 18), text: 'Results'),
            Tab(icon: Icon(Icons.analytics_rounded,  size: 18), text: 'Analytics'),
          ],
        ),
      ),
      body: Column(children: [
        Container(
          color: _cAccent,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          child: Row(children: [
            Expanded(child: _drop<String>(
              value: _cls,
              items: _kClasses
                  .map((c) => DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) => setState(() => _cls = v!),
            )),
            const SizedBox(width: 8),
            Expanded(child: _drop<String>(
              value: _subject,
              items: _kSubjects
                  .map((s) => DropdownMenuItem(value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) => setState(() => _subject = v!),
            )),
          ]),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              _EnterTab(
                cls: _cls, subject: _subject,
                examName: _examName, totalMarks: _totalMarks,
                onExamNameChanged: (v) => setState(() => _examName = v),
                onTotalChanged:    (v) => setState(() => _totalMarks = v),
                onSave: _saveAllMarks,
                bgColor: bgColor, cardColor: cardColor,
                borderColor: borderColor, isDark: isDark,
              ),
              _ResultsTab(
                cls: _cls, subject: _subject,
                onPdf:   _generatePdf,
                onShare: _sharePdfViaWhatsApp,
                bgColor: bgColor, cardColor: cardColor,
                borderColor: borderColor, isDark: isDark,
              ),
              _AnalyticsTab(
                cls: _cls, subject: _subject,
                bgColor: bgColor, cardColor: cardColor,
                borderColor: borderColor, isDark: isDark,
              ),
            ],
          ),
        ),
      ]),
    );
  }

  Widget _drop<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.15),
            borderRadius: BorderRadius.circular(11),
            border:
            Border.all(color: Colors.white.withOpacity(0.2), width: 0.5)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            dropdownColor: const Color(0xFF534AB7),
            iconEnabledColor: Colors.white,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            isExpanded: true,
            items: items,
            onChanged: onChanged,
          ),
        ),
      );
}

// ════════════════════════════════════════════════════
//  TAB 1 — ENTER MARKS
// ════════════════════════════════════════════════════
class _EnterTab extends StatefulWidget {
  final String cls, subject, examName;
  final int totalMarks;
  final ValueChanged<String> onExamNameChanged;
  final ValueChanged<int>    onTotalChanged;
  final Future<void> Function(
      List<LocalDocument>,
      Map<String, TextEditingController>) onSave;
  final Color bgColor, cardColor, borderColor;
  final bool isDark;

  const _EnterTab({
    required this.cls,      required this.subject,
    required this.examName, required this.totalMarks,
    required this.onExamNameChanged, required this.onTotalChanged,
    required this.onSave,
    required this.bgColor,  required this.cardColor,
    required this.borderColor, required this.isDark,
  });

  @override
  State<_EnterTab> createState() => _EnterTabState();
}

class _EnterTabState extends State<_EnterTab> {
  final Map<String, TextEditingController> _controllers = {};
  final _examCtrl  = TextEditingController();
  final _totalCtrl = TextEditingController(text: '100');
  bool  _saving    = false;

  @override
  void dispose() {
    for (final c in _controllers.values) c.dispose();
    _examCtrl.dispose();
    _totalCtrl.dispose();
    super.dispose();
  }

  TextEditingController _ctrl(String id) =>
      _controllers.putIfAbsent(id, () => TextEditingController());

  @override
  Widget build(BuildContext context) {
    final textPrimary   = widget.isDark ? Colors.white       : const Color(0xFF1A1A2E);
    final textSecondary = widget.isDark ? Colors.white60     : const Color(0xFF6B7280);
    final textTertiary  = widget.isDark ? Colors.white30     : const Color(0xFF9CA3AF);

    return StreamBuilder<LocalSnapshot>(
      stream: HiveService.collection('students')
          .where('class',            isEqualTo: widget.cls)
          .where('subjects', arrayContains: widget.subject)
          .snapshots(),
      builder: (ctx, snap) {
        if (!snap.hasData) {
          return const Center(
              child: CircularProgressIndicator(color: _cAccent));
        }

        // FIX: sort students by roll number ascending
        final students = List.of(snap.data!.docs)
          ..sort((a, b) {
            final rollA = int.tryParse(a['roll']?.toString() ?? '') ?? 9999;
            final rollB = int.tryParse(b['roll']?.toString() ?? '') ?? 9999;
            return rollA.compareTo(rollB);
          });

        if (students.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: _cAccent.withOpacity(0.08),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.people_outline_rounded,
                      size: 48, color: _cAccent.withOpacity(0.5)),
                ),
                const SizedBox(height: 16),
                Text('No ${widget.subject} students in ${widget.cls}',
                    style: TextStyle(color: textTertiary, fontSize: 14)),
              ],
            ),
          );
        }

        return FutureBuilder<LocalSnapshot>(
          future: widget.examName.trim().isEmpty
              ? null
              : HiveService.collection('marks')
              .where('class',    isEqualTo: widget.cls)
              .where('subject',  isEqualTo: widget.subject)
              .where('examName', isEqualTo: widget.examName.trim())
              .get(),
          builder: (ctx, existSnap) {
            if (existSnap.hasData) {
              for (final d in existSnap.data!.docs) {
                final sid = d['studentId'] as String;
                final m   = d['marks'].toString();
                if (_controllers[sid] == null) {
                  _controllers[sid] = TextEditingController(text: m);
                } else if (_controllers[sid]!.text.isEmpty) {
                  _controllers[sid]!.text = m;
                }
              }
            }

            return Column(children: [
              // ── Exam config card ───────────────────────────
              Container(
                margin:  const EdgeInsets.all(16),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: widget.cardColor,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: widget.borderColor, width: 0.5),
                ),
                child: Column(children: [
                  Row(children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _examCtrl,
                        style: TextStyle(color: textPrimary, fontSize: 14),
                        decoration: InputDecoration(
                          labelText: 'Exam Name',
                          labelStyle:
                          TextStyle(color: textSecondary, fontSize: 13),
                          hintText: 'e.g. Unit Test 1',
                          hintStyle: TextStyle(color: textTertiary),
                          prefixIcon: Icon(Icons.assignment_rounded,
                              size: 18, color: _cAccent),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide:
                              BorderSide(color: widget.borderColor)),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide: BorderSide(
                                  color: widget.borderColor, width: 0.5)),
                          focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide:
                              const BorderSide(color: _cAccent)),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          filled: true,
                          fillColor: widget.bgColor,
                        ),
                        onChanged: widget.onExamNameChanged,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _totalCtrl,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly
                        ],
                        style: TextStyle(color: textPrimary, fontSize: 14),
                        decoration: InputDecoration(
                          labelText: 'Out of',
                          labelStyle:
                          TextStyle(color: textSecondary, fontSize: 13),
                          prefixIcon: Icon(Icons.score_rounded,
                              size: 18, color: _cAccent),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide:
                              BorderSide(color: widget.borderColor)),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide: BorderSide(
                                  color: widget.borderColor, width: 0.5)),
                          focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide:
                              const BorderSide(color: _cAccent)),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                          filled: true,
                          fillColor: widget.bgColor,
                        ),
                        onChanged: (v) =>
                            widget.onTotalChanged(int.tryParse(v) ?? 100),
                      ),
                    ),
                  ]),
                  if (widget.examName.trim().isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: _cAccent.withOpacity(0.07),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                            color: _cAccent.withOpacity(0.15), width: 0.5),
                      ),
                      child: Row(children: [
                        Icon(Icons.info_outline_rounded,
                            size: 14, color: _cAccent.withOpacity(0.8)),
                        const SizedBox(width: 6),
                        Text(
                          'Entering for: ${widget.examName.trim()}  •  Out of ${widget.totalMarks}',
                          style: TextStyle(
                              fontSize: 12,
                              color: _cAccent.withOpacity(0.9),
                              fontWeight: FontWeight.w500),
                        ),
                      ]),
                    ),
                  ],
                ]),
              ),

              // ── Header row ─────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('${students.length} students',
                        style: TextStyle(
                            fontSize: 13,
                            color: textSecondary,
                            fontWeight: FontWeight.w600)),
                    TextButton.icon(
                      onPressed: () {
                        for (final c in _controllers.values) c.clear();
                        setState(() {});
                      },
                      icon: Icon(Icons.clear_all_rounded,
                          size: 16, color: _cAccent),
                      label: Text('Clear All',
                          style: TextStyle(
                              color: _cAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),

              // ── Student list ───────────────────────────────
              Expanded(
                child: ListView.builder(
                  // FIX: add system nav bar height so last card isn't hidden
                  padding: EdgeInsets.fromLTRB(
                      16, 4, 16,
                      MediaQuery.of(context).padding.bottom + 100),
                  itemCount: students.length,
                  itemBuilder: (ctx, i) {
                    final s     = students[i];
                    final ctrl  = _ctrl(s.id);
                    final marks = int.tryParse(ctrl.text) ?? -1;
                    final valid = marks >= 0 && marks <= widget.totalMarks;
                    final g     = marks >= 0 && valid
                        ? _grade(marks, widget.totalMarks)
                        : null;

                    return Container(
                      margin:  const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: widget.cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: widget.borderColor, width: 0.5),
                      ),
                      child: Row(children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: _cAccent.withOpacity(0.10),
                          child: Text(
                            (s['name'] ?? '?')[0].toUpperCase(),
                            style: const TextStyle(
                                color: _cAccent,
                                fontWeight: FontWeight.w700,
                                fontSize: 14),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(s['name'] ?? '',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 14,
                                        color: textPrimary,
                                        letterSpacing: -0.2)),
                                const SizedBox(height: 2),
                                Text('Roll ${s["roll"] ?? "-"}',
                                    style: TextStyle(
                                        fontSize: 11, color: textTertiary)),
                              ],
                            )),
                        SizedBox(
                          width: 80,
                          child: TextField(
                            controller: ctrl,
                            keyboardType: TextInputType.number,
                            inputFormatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(3),
                            ],
                            textAlign: TextAlign.center,
                            onChanged: (_) => setState(() {}),
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                                color: textPrimary),
                            decoration: InputDecoration(
                              hintText: '0',
                              hintStyle: TextStyle(color: textTertiary),
                              suffixText: '/${widget.totalMarks}',
                              suffixStyle: TextStyle(
                                  fontSize: 11, color: textTertiary),
                              filled: true,
                              fillColor: widget.bgColor,
                              border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(11)),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 10),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: BorderSide(
                                  color: marks >= 0 && !valid
                                      ? _cRed
                                      : widget.borderColor,
                                  width: 0.5,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(11),
                                borderSide: const BorderSide(
                                    color: _cAccent, width: 1.5),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        if (g != null)
                          Container(
                            width: 38, height: 38,
                            decoration: BoxDecoration(
                              color: g.color.withOpacity(0.10),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                  color: g.color.withOpacity(0.3),
                                  width: 0.5),
                            ),
                            child: Center(
                              child: Text(g.label,
                                  style: TextStyle(
                                      color: g.color,
                                      fontWeight: FontWeight.w700,
                                      fontSize: 13)),
                            ),
                          )
                        else
                          const SizedBox(width: 38),
                      ]),
                    );
                  },
                ),
              ),

              // ── Save button ────────────────────────────────
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: widget.cardColor,
                  border: Border(
                      top: BorderSide(
                          color: widget.borderColor, width: 0.5)),
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: _saving
                        ? null
                        : () async {
                      setState(() => _saving = true);
                      await widget.onSave(students, _controllers);
                      if (mounted) setState(() => _saving = false);
                    },
                    icon: _saving
                        ? const SizedBox(
                        width: 18, height: 18,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2))
                        : const Icon(Icons.save_rounded),
                    label: Text(_saving ? 'Saving...' : 'Save All Marks',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _cAccent,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                  ),
                ),
              ),
            ]);
          },
        );
      },
    );
  }
}

// ════════════════════════════════════════════════════
//  TAB 2 — RESULTS
// ════════════════════════════════════════════════════
class _ResultsTab extends StatefulWidget {
  final String cls, subject;
  final Future<void> Function(List<Map<String, dynamic>>) onPdf;
  final Future<void> Function(List<Map<String, dynamic>>) onShare;
  final Color bgColor, cardColor, borderColor;
  final bool isDark;

  const _ResultsTab({
    required this.cls,     required this.subject,
    required this.onPdf,   required this.onShare,
    required this.bgColor, required this.cardColor,
    required this.borderColor, required this.isDark,
  });

  @override
  State<_ResultsTab> createState() => _ResultsTabState();
}

class _ResultsTabState extends State<_ResultsTab> {
  String? _selectedExam;
  bool    _sharing = false;

  String _gradeLabel(int pct) {
    for (final g in _kGrades) if (pct >= g.min) return g.label;
    return 'F';
  }

  Future<void> _sendWhatsApp(
      Map<String, dynamic> r, String template) async {
    final name  = r['studentName'] as String? ?? '';
    final marks = r['marks']       as int?    ?? 0;
    final total = r['totalMarks']  as int?    ?? 100;
    final pct   = r['percentage']  as int?    ?? 0;
    final grade = _gradeLabel(pct);
    final phone =
    (r['phone'] as String? ?? '').replaceAll(RegExp(r'\D'), '');
    if (phone.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No current phone number available')),
        );
      }
      return;
    }
    final msg = template
        .replaceAll('{name}',       name)
        .replaceAll('{marks}',      '$marks')
        .replaceAll('{total}',      '$total')
        .replaceAll('{percentage}', '$pct%')
        .replaceAll('{grade}',      grade)
        .replaceAll('{subject}',    widget.subject)
        .replaceAll('{exam}',       _selectedExam ?? '');
    final encoded = Uri.encodeComponent(msg);
    final url = phone.isNotEmpty
        ? 'https://wa.me/91$phone?text=$encoded'
        : 'https://wa.me/?text=$encoded';
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  void _showBulkMessageSheet(
      BuildContext context, List<Map<String, dynamic>> results) {
    final msgCtrl = TextEditingController(
      text: 'Dear Parent, your ward {name} has scored {marks}/{total} '
          '({percentage}) in {exam} – {subject}. Grade: {grade}.',
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setBS) => DraggableScrollableSheet(
          initialChildSize: 0.85,
          minChildSize:     0.5,
          maxChildSize:     0.95,
          builder: (_, scrollCtrl) => Container(
            decoration: BoxDecoration(
              color: widget.cardColor,
              borderRadius:
              const BorderRadius.vertical(top: Radius.circular(20)),
            ),
            child: Column(children: [
              Container(
                margin: const EdgeInsets.only(top: 10),
                width: 40, height: 4,
                decoration: BoxDecoration(
                    color: widget.borderColor,
                    borderRadius: BorderRadius.circular(2)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 0),
                child: Row(children: [
                  Container(
                    width: 36, height: 36,
                    decoration: BoxDecoration(
                      color: _cWAGreen.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(Icons.send_rounded,
                        color: _cWAGreen, size: 18),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Bulk Message Parents',
                              style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: widget.isDark
                                      ? Colors.white
                                      : const Color(0xFF1A1A2E))),
                          Text('Send via WhatsApp',
                              style: TextStyle(
                                  fontSize: 11,
                                  color: widget.isDark
                                      ? Colors.white38
                                      : Colors.black45)),
                        ]),
                  ),
                  IconButton(
                    icon: Icon(Icons.close_rounded,
                        color: widget.isDark
                            ? Colors.white60
                            : Colors.black54),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ]),
              ),
              Divider(height: 20, color: widget.borderColor),
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 0),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Message Template',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: widget.isDark
                                  ? Colors.white
                                  : const Color(0xFF1A1A2E))),
                      const SizedBox(height: 4),
                      Text(
                        'Use: {name} {marks} {total} {percentage} {grade} {subject} {exam}',
                        style: TextStyle(
                            fontSize: 10,
                            color: widget.isDark
                                ? Colors.white30
                                : Colors.grey.shade500),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: msgCtrl,
                        maxLines: 4,
                        style: TextStyle(
                            color: widget.isDark
                                ? Colors.white
                                : const Color(0xFF1A1A2E),
                            fontSize: 13),
                        decoration: InputDecoration(
                          filled: true,
                          fillColor: widget.bgColor,
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide: BorderSide(
                                  color: widget.borderColor, width: 0.5)),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide: BorderSide(
                                  color: widget.borderColor, width: 0.5)),
                          focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(11),
                              borderSide: const BorderSide(
                                  color: _cAccent, width: 1.5)),
                          contentPadding: const EdgeInsets.all(12),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(children: [
                        const Icon(Icons.people_outline_rounded,
                            size: 15, color: _cAccent),
                        const SizedBox(width: 4),
                        Text('${results.length} recipients',
                            style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                fontSize: 13,
                                color: _cAccent)),
                      ]),
                    ]),
              ),
              Divider(height: 16, color: widget.borderColor),
              Expanded(
                child: ListView.builder(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  itemCount: results.length,
                  itemBuilder: (_, i) {
                    final r     = results[i];
                    final name  = r['studentName'] as String? ?? '';
                    final pct   = r['percentage']  as int?    ?? 0;
                    final phone = (r['phone'] as String? ?? '').trim();
                    final g     = _grade(
                        r['marks']      as int? ?? 0,
                        r['totalMarks'] as int? ?? 100);

                    return Container(
                      margin:  const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: widget.bgColor,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                            color: widget.borderColor, width: 0.5),
                      ),
                      child: Row(children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: _cAccent.withOpacity(0.10),
                          child: Text(
                            name.isNotEmpty ? name[0].toUpperCase() : '?',
                            style: const TextStyle(
                                color: _cAccent,
                                fontWeight: FontWeight.w700,
                                fontSize: 13),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13,
                                          color: widget.isDark
                                              ? Colors.white
                                              : const Color(0xFF1A1A2E))),
                                  Text(
                                    phone.isNotEmpty
                                        ? '📱 $phone  •  ${r["marks"]}/${r["totalMarks"]}  •  $pct%'
                                        : '⚠️ No phone  •  ${r["marks"]}/${r["totalMarks"]}  •  $pct%',
                                    style: TextStyle(
                                        fontSize: 10,
                                        color: phone.isEmpty
                                            ? _cAmber
                                            : widget.isDark
                                            ? Colors.white38
                                            : Colors.grey.shade500),
                                  ),
                                ])),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: g.color.withOpacity(0.10),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                                color: g.color.withOpacity(0.3), width: 0.5),
                          ),
                          child: Text(g.label,
                              style: TextStyle(
                                  color: g.color,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11)),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _sendWhatsApp(r, msgCtrl.text),
                          child: Container(
                            width: 34, height: 34,
                            decoration: BoxDecoration(
                              color: _cWAGreen,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.send_rounded,
                                color: Colors.white, size: 15),
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                    14, 8, 14,
                    MediaQuery.of(context).padding.bottom + 14),
                child: SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    icon:  const Icon(Icons.send_rounded),
                    label: Text('Send to All (${results.length})',
                        style: const TextStyle(
                            fontSize: 15, fontWeight: FontWeight.w700)),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _cWAGreen,
                      foregroundColor: Colors.white,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: () async {
                      Navigator.pop(ctx);
                      for (final r in results) {
                        await _sendWhatsApp(r, msgCtrl.text);
                        await Future.delayed(
                            const Duration(milliseconds: 600));
                      }
                    },
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final textPrimary   = widget.isDark ? Colors.white   : const Color(0xFF1A1A2E);
    final textSecondary = widget.isDark ? Colors.white60 : const Color(0xFF6B7280);
    final textTertiary  = widget.isDark ? Colors.white30 : const Color(0xFF9CA3AF);

    return StreamBuilder<LocalSnapshot>(
      stream: HiveService.collection('students').snapshots(),
      builder: (context, studentSnap) {
        if (studentSnap.hasError) {
          return const Center(child: Text('Unable to load student details'));
        }
        if (!studentSnap.hasData) {
          return const Center(child: CircularProgressIndicator(color: _cAccent));
        }
        final students = <String, Map<String, dynamic>>{
          for (final doc in studentSnap.data!.docs)
            doc.id: Map<String, dynamic>.from(doc.data() as Map),
        };
        return StreamBuilder<LocalSnapshot>(
          stream: HiveService.collection('marks')
              .where('class',   isEqualTo: widget.cls)
              .where('subject', isEqualTo: widget.subject)
              .snapshots(),
          builder: (ctx, snap) {
            if (!snap.hasData) {
              return const Center(
                  child: CircularProgressIndicator(color: _cAccent));
            }

            final docs = snap.data!.docs;

            if (docs.isEmpty) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: _cAccent.withOpacity(0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.assignment_outlined,
                          size: 48, color: _cAccent.withOpacity(0.5)),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'No marks saved yet for\n${widget.cls} – ${widget.subject}',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: textTertiary, fontSize: 14),
                    ),
                  ],
                ),
              );
            }

            final exams = docs
                .map((d) => (d.data() as Map)['examName'] as String? ?? '')
                .toSet()
                .toList()
              ..sort();

            if (!exams.contains(_selectedExam)) _selectedExam = exams.first;

            final results = docs
                .where((d) => (d.data() as Map)['examName'] == _selectedExam)
                .map((d) => _currentStudentDetails(
                Map<String, dynamic>.from(d.data() as Map), students))
                .toList()
              ..sort((a, b) {
                final rollA = int.tryParse(a['studentRoll'].toString()) ?? 9999;
                final rollB = int.tryParse(b['studentRoll'].toString()) ?? 9999;
                return rollA.compareTo(rollB);
              });

            final avg = results.isEmpty
                ? 0.0
                : results
                .map((r) => (r['percentage'] as int? ?? 0))
                .reduce((a, b) => a + b) /
                results.length;
            final pass    = results
                .where((r) => (r['percentage'] as int? ?? 0) >= 35)
                .length;
            final highest = results.isEmpty
                ? 0
                : results
                .map((r) => r['marks'] as int? ?? 0)
                .reduce((a, b) => a > b ? a : b);

            return Column(children: [
              // ── Exam selector ────────────────────────────────
              Container(
                color: widget.cardColor,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Select Exam',
                          style: TextStyle(
                              fontSize: 11,
                              color: textTertiary,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.4)),
                      const SizedBox(height: 8),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: exams.map((e) {
                            final sel = e == _selectedExam;
                            return GestureDetector(
                              onTap: () => setState(() => _selectedExam = e),
                              child: Container(
                                margin: const EdgeInsets.only(
                                    right: 8, bottom: 12),
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 8),
                                decoration: BoxDecoration(
                                  color: sel
                                      ? _cAccent
                                      : _cAccent.withOpacity(0.08),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                    color: sel
                                        ? _cAccent
                                        : widget.borderColor,
                                    width: 0.5,
                                  ),
                                ),
                                child: Text(e,
                                    style: TextStyle(
                                        color: sel
                                            ? Colors.white
                                            : textSecondary,
                                        fontWeight: FontWeight.w600,
                                        fontSize: 12)),
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    ]),
              ),

              // ── Stats summary ────────────────────────────────
              if (results.isNotEmpty)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  padding: const EdgeInsets.symmetric(
                      vertical: 14, horizontal: 8),
                  decoration: BoxDecoration(
                    color: widget.cardColor,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                        color: widget.borderColor, width: 0.5),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      _stat('${results.length}', 'Total',   _cAccent, textTertiary),
                      _divider(widget.borderColor),
                      _stat('${avg.toStringAsFixed(1)}%', 'Avg', _cGreen, textTertiary),
                      _divider(widget.borderColor),
                      _stat('$pass', 'Pass', _cGreen, textTertiary),
                      _divider(widget.borderColor),
                      _stat('${results.length - pass}', 'Fail', _cRed, textTertiary),
                      _divider(widget.borderColor),
                      _stat('$highest', 'Highest', _cAmber, textTertiary),
                    ],
                  ),
                ),

              // ── Result list ──────────────────────────────────
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
                  itemCount: results.length,
                  itemBuilder: (ctx, i) {
                    final r     = results[i];
                    final marks = r['marks']      as int? ?? 0;
                    final total = r['totalMarks'] as int? ?? 100;
                    final pct   = r['percentage'] as int? ?? 0;
                    final name  = r['studentName'] as String? ?? '';
                    final roll  = r['studentRoll']?.toString() ?? '-';
                    final g     = _grade(marks, total);

                    return Container(
                      margin:  const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: widget.cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: g.color.withOpacity(0.2), width: 0.5),
                      ),
                      child: Row(children: [
                        // Roll number badge instead of rank medal
                        Container(
                          width: 38, height: 38,
                          decoration: BoxDecoration(
                            color: _cAccent.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: _cAccent.withOpacity(0.15), width: 0.5),
                          ),
                          child: Center(
                            child: Text(roll,
                                style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12,
                                    color: textSecondary)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                            child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: textPrimary,
                                          letterSpacing: -0.2)),
                                  const SizedBox(height: 5),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: (pct / 100).clamp(0.0, 1.0),
                                      minHeight: 5,
                                      backgroundColor:
                                      _cAccent.withOpacity(0.08),
                                      valueColor: AlwaysStoppedAnimation(
                                          _pctColor(pct.toDouble())),
                                    ),
                                  ),
                                ])),
                        const SizedBox(width: 12),
                        Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text('$marks/$total',
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 15,
                                      color: textPrimary)),
                              Text('$pct%',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: _pctColor(pct.toDouble()))),
                            ]),
                        const SizedBox(width: 8),
                        Container(
                          width: 36, height: 36,
                          decoration: BoxDecoration(
                            color: g.color.withOpacity(0.10),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: g.color.withOpacity(0.3), width: 0.5),
                          ),
                          child: Center(
                            child: Text(g.label,
                                style: TextStyle(
                                    color: g.color,
                                    fontWeight: FontWeight.w700,
                                    fontSize: 12)),
                          ),
                        ),
                      ]),
                    );
                  },
                ),
              ),

              // ── Action buttons ───────────────────────────────
              if (results.isNotEmpty)
                Container(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                  decoration: BoxDecoration(
                    color: widget.cardColor,
                    border: Border(
                        top: BorderSide(
                            color: widget.borderColor, width: 0.5)),
                  ),
                  child: Column(children: [
                    // Row 1: Export PDF + Share PDF on WhatsApp
                    Row(children: [
                      Expanded(
                        child: SizedBox(
                          height: 50,
                          child: ElevatedButton.icon(
                            icon:  const Icon(
                                Icons.picture_as_pdf_outlined, size: 18),
                            label: const Text('Export PDF',
                                style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _cAccent,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: () => widget.onPdf(results),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: SizedBox(
                          height: 50,
                          child: ElevatedButton.icon(
                            icon: _sharing
                                ? const SizedBox(
                                width: 16, height: 16,
                                child: CircularProgressIndicator(
                                    color: Colors.white, strokeWidth: 2))
                                : const Icon(Icons.share_rounded, size: 18),
                            label: Text(
                                _sharing ? 'Sharing…' : 'WhatsApp PDF',
                                style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700)),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: _cWAGreen,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: _sharing
                                ? null
                                : () async {
                              setState(() => _sharing = true);
                              await widget.onShare(results);
                              if (mounted) {
                                setState(() => _sharing = false);
                              }
                            },
                          ),
                        ),
                      ),
                    ]),
                    const SizedBox(height: 10),
                    // Row 2: Bulk Message Parents
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: ElevatedButton.icon(
                        icon:  const Icon(Icons.send_rounded),
                        label: Text(
                            'Bulk Message Parents (${results.length})',
                            style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _cWAGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () =>
                            _showBulkMessageSheet(context, results),
                      ),
                    ),
                  ]),
                ),
            ]);
          },
        );
      },
    );
  }

  Widget _stat(String v, String l, Color c, Color labelColor) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(v,
            style: TextStyle(
                fontWeight: FontWeight.w700, fontSize: 13, color: c)),
        const SizedBox(height: 2),
        Text(l, style: TextStyle(fontSize: 10, color: labelColor)),
      ]);

  Widget _divider(Color borderColor) =>
      Container(height: 24, width: 1, color: borderColor);
}

// ════════════════════════════════════════════════════
//  TAB 3 — ANALYTICS
// ════════════════════════════════════════════════════
class _AnalyticsTab extends StatelessWidget {
  final String cls, subject;
  final Color bgColor, cardColor, borderColor;
  final bool isDark;

  const _AnalyticsTab({
    required this.cls,     required this.subject,
    required this.bgColor, required this.cardColor,
    required this.borderColor, required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    final textPrimary   = isDark ? Colors.white   : const Color(0xFF1A1A2E);
    final textSecondary = isDark ? Colors.white60 : const Color(0xFF6B7280);
    final textTertiary  = isDark ? Colors.white30 : const Color(0xFF9CA3AF);

    return StreamBuilder<LocalSnapshot>(
      stream: HiveService.collection('students').snapshots(),
      builder: (context, studentSnap) {
        if (studentSnap.hasError) {
          return const Center(child: Text('Unable to load student details'));
        }
        if (!studentSnap.hasData) {
          return const Center(child: CircularProgressIndicator(color: _cAccent));
        }
        final students = <String, Map<String, dynamic>>{
          for (final doc in studentSnap.data!.docs)
            doc.id: Map<String, dynamic>.from(doc.data() as Map),
        };
        return StreamBuilder<LocalSnapshot>(
          stream: HiveService.collection('marks')
              .where('class',   isEqualTo: cls)
              .where('subject', isEqualTo: subject)
              .snapshots(),
          builder: (ctx, snap) {
            if (!snap.hasData) {
              return const Center(
                  child: CircularProgressIndicator(color: _cAccent));
            }

            final docs = snap.data!.docs;
            if (docs.isEmpty) {
              return Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: _cAccent.withOpacity(0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.analytics_rounded,
                          size: 48, color: _cAccent.withOpacity(0.5)),
                    ),
                    const SizedBox(height: 16),
                    Text('No data for $cls – $subject',
                        style: TextStyle(color: textTertiary, fontSize: 14)),
                  ],
                ),
              );
            }

            final Map<String, List<Map<String, dynamic>>> byStudent = {};
            for (final d in docs) {
              final data = _currentStudentDetails(
                  Map<String, dynamic>.from(d.data() as Map), students);
              final sid  = data['studentId'] as String;
              byStudent.putIfAbsent(sid, () => []).add(data);
            }

            final analytics = byStudent.entries.map((e) {
              final records = e.value;
              final name  = records.first['studentName'] as String? ?? '';
              final avg   = records
                  .map((r) => (r['percentage'] as int? ?? 0))
                  .reduce((a, b) => a + b) /
                  records.length;
              final best  = records
                  .map((r) => r['percentage'] as int? ?? 0)
                  .reduce((a, b) => a > b ? a : b);
              final worst = records
                  .map((r) => r['percentage'] as int? ?? 0)
                  .reduce((a, b) => a < b ? a : b);
              return {
                'name': name, 'avg': avg,
                'best': best, 'worst': worst,
                'count': records.length
              };
            }).toList()
              ..sort((a, b) =>
                  (b['avg'] as double).compareTo(a['avg'] as double));

            final classAvg = analytics.isEmpty
                ? 0.0
                : analytics
                .map((a) => a['avg'] as double)
                .reduce((a, b) => a + b) /
                analytics.length;

            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // ── Class average banner ─────────────────────
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: _cAccent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('CLASS AVERAGE',
                                    style: TextStyle(
                                        color: Colors.white60,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.8)),
                                const SizedBox(height: 4),
                                Text('${classAvg.toStringAsFixed(1)}%',
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 32,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.5)),
                                Text('$cls  •  $subject',
                                    style: const TextStyle(
                                        color: Colors.white60, fontSize: 12)),
                              ])),
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text('${analytics.length}',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700)),
                            const Text('Students',
                                style: TextStyle(
                                    color: Colors.white60, fontSize: 12)),
                          ]),
                    ]),
                  ),

                  const SizedBox(height: 20),

                  Text('Student Performance',
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: textPrimary,
                          letterSpacing: -0.2)),

                  const SizedBox(height: 12),

                  ...analytics.asMap().entries.map((e) {
                    final i     = e.key;
                    final a     = e.value;
                    final avg   = a['avg']   as double;
                    final name  = a['name']  as String;
                    final best  = a['best']  as int;
                    final worst = a['worst'] as int;
                    final cnt   = a['count'] as int;
                    final col   = _pctColor(avg);

                    return Container(
                      margin:  const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: col.withOpacity(0.2), width: 0.5),
                      ),
                      child: Column(children: [
                        Row(children: [
                          Container(
                            width: 28, height: 28,
                            decoration: BoxDecoration(
                              color: i == 0
                                  ? const Color(0xFFFFD700)
                                  : i == 1
                                  ? const Color(0xFFC0C0C0)
                                  : i == 2
                                  ? const Color(0xFFCD7F32)
                                  : _cAccent.withOpacity(0.10),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                                child: Text('${i + 1}',
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: i < 3
                                            ? Colors.white
                                            : textSecondary))),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(name,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: textPrimary,
                                      letterSpacing: -0.2))),
                          Text('${avg.toStringAsFixed(1)}%',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  color: col)),
                        ]),
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (avg / 100).clamp(0.0, 1.0),
                            minHeight: 6,
                            backgroundColor: _cAccent.withOpacity(0.08),
                            valueColor: AlwaysStoppedAnimation(col),
                          ),
                        ),
                        const SizedBox(height: 10),
                        Row(children: [
                          _chip('$cnt exams', _cAccent),
                          const SizedBox(width: 6),
                          _chip('Best $best%', _cGreen),
                          const SizedBox(width: 6),
                          _chip('Worst $worst%',
                              worst < 35 ? _cRed : _cAmber),
                          if (avg < 35) ...[
                            const Spacer(),
                            const Text('⚠️ Failing',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: _cRed,
                                    fontWeight: FontWeight.w600)),
                          ],
                        ]),
                      ]),
                    );
                  }),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _chip(String t, Color c) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
        color: c.withOpacity(0.10),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: c.withOpacity(0.2), width: 0.5)),
    child: Text(t,
        style: TextStyle(
            fontSize: 10, color: c, fontWeight: FontWeight.w600)),
  );
}

