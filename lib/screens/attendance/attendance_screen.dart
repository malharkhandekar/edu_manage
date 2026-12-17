import 'dart:async';
import 'dart:io';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import '../../services/user_services.dart';

const _kAccent  = Color(0xFF6C63FF);
const _kGreen   = Color(0xFF059669);
const _kRed     = Color(0xFFDC2626);
const _kAmber   = Color(0xFFD97706);
const _kWAGreen = Color(0xFF25D366);

// Use current student details for display without rewriting attendance records.
Map<String, dynamic> _currentAttendanceDetails(
    QueryDocumentSnapshot doc, Map<String, Map<String, dynamic>> students) {
  final record = Map<String, dynamic>.from(doc.data() as Map);
  final student = students[record['studentId']?.toString()];
  if (student != null) {
    final name = student['name']?.toString().trim() ?? '';
    if (name.isNotEmpty) record['studentName'] = name;
    // Keep the original roll if a student moved to a different class.
    if (student['class'] == record['class']) {
      record['studentRoll'] = student['roll'] ?? record['studentRoll'];
    }
    record['parentPhone'] = student['phone']?.toString() ?? '';
  } else {
    // Keep the historic attendance for deleted students, not stale contact data.
    record['parentPhone'] = '';
  }
  return record;
}

String _historyStudentId(QueryDocumentSnapshot doc) {
  final data = doc.data() as Map;
  final id = data['studentId']?.toString() ?? '';
  return id.isEmpty ? doc.id : id;
}

class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});
  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late final Stream<QuerySnapshot> _historyStudentsStream;

  String selectedClass   = "Class 1";
  String selectedSubject = "All";
  String analyticsClass  = "Class 1";
  String search          = "";

  DateTime selectedDate = DateTime.now();

  String get selectedDateStr =>
      "${selectedDate.year.toString().padLeft(4, '0')}-"
          "${selectedDate.month.toString().padLeft(2, '0')}-"
          "${selectedDate.day.toString().padLeft(2, '0')}";

  final searchController = TextEditingController();

  final List<String> classes = [
    "Class 1","Class 2","Class 3","Class 4","Class 5",
    "Class 6","Class 7","Class 8","Class 9","Class 10",
  ];
  final List<String> subjects = [
    "All","English","Math","Science","Computer","Sanskrit"
  ];

  final Map<String, String> attendance = {};
  bool _isSaving = false;

  int get presentCount => attendance.values.where((e) => e == "Present").length;
  int get absentCount  => attendance.values.where((e) => e == "Absent").length;
  int get leaveCount   => attendance.values.where((e) => e == "Leave").length;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
    _historyStudentsStream = UserService.userCollection("students").snapshots();
  }

  @override
  void dispose() {
    _tabController.dispose();
    searchController.dispose();
    super.dispose();
  }

  Color _statusColor(String status) {
    if (status == "Present") return _kGreen;
    if (status == "Absent")  return _kRed;
    return _kAmber;
  }

  Color _pctColor(double pct) {
    if (pct >= 85) return _kGreen;
    if (pct >= 75) return _kAmber;
    return _kRed;
  }

  void _cycleStatus(String studentId) {
    final current = attendance[studentId] ?? "Present";
    final next = current == "Present" ? "Absent"
        : current == "Absent"  ? "Leave"
        : "Present";
    HapticFeedback.lightImpact();
    setState(() => attendance[studentId] = next);
  }

  // ── Compact purple dropdown ─────────────────────────────
  Widget _drop<T>({
    required T value,
    required List<T> items,
    required ValueChanged<T?> onChanged,
    IconData? icon,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.15),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: Colors.white.withOpacity(0.2), width: 0.5),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          dropdownColor: const Color(0xFF534AB7),
          iconEnabledColor: Colors.white,
          style: const TextStyle(color: Colors.white, fontSize: 13),
          isExpanded: true,
          items: items.map((e) => DropdownMenuItem<T>(
            value: e, child: Text(e.toString()),
          )).toList(),
          onChanged: onChanged,
        ),
      ),
    );
  }

  // ── Inline date chip ────────────────────────────────────
  Widget _datechip() {
    return GestureDetector(
      onTap: () async {
        final picked = await showDatePicker(
          context: context,
          initialDate: selectedDate,
          firstDate: DateTime(2020),
          lastDate: DateTime.now(),
          builder: (ctx, child) => Theme(
            data: Theme.of(ctx).copyWith(
              colorScheme: const ColorScheme.light(primary: _kAccent),
            ),
            child: child!,
          ),
        );
        if (picked != null && mounted) {
          setState(() {
            selectedDate = picked;
            attendance.updateAll((_, __) => "Present");
          });
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.white.withOpacity(0.15),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: Colors.white.withOpacity(0.2), width: 0.5),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.calendar_today_rounded,
                size: 14, color: Colors.white),
            const SizedBox(width: 6),
            Text(selectedDateStr,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w600)),
            const SizedBox(width: 4),
            const Icon(Icons.arrow_drop_down_rounded,
                size: 16, color: Colors.white70),
          ],
        ),
      ),
    );
  }

  // ── Swipe card ──────────────────────────────────────────
  Widget _buildSwipeCard(QueryDocumentSnapshot student, Color cardColor,
      Color borderColor, Color textPrimary, Color textTertiary) {
    final id     = student.id;
    final status = attendance[id] ?? "Present";
    final color  = _statusColor(status);

    return Dismissible(
      key: ValueKey("$id-$status"),
      resizeDuration: null,
      confirmDismiss: (direction) async {
        HapticFeedback.mediumImpact();
        setState(() {
          attendance[id] = direction == DismissDirection.startToEnd
              ? "Present"
              : "Absent";
        });
        return false;
      },
      background: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: _kGreen.withOpacity(0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _kGreen.withOpacity(0.3), width: 0.5),
        ),
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.only(left: 20),
        child: Row(children: [
          const Icon(Icons.check_circle_rounded, color: _kGreen, size: 22),
          const SizedBox(width: 8),
          Text("Present",
              style: TextStyle(
                  color: _kGreen,
                  fontWeight: FontWeight.w700, fontSize: 14)),
        ]),
      ),
      secondaryBackground: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        decoration: BoxDecoration(
          color: _kRed.withOpacity(0.12),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _kRed.withOpacity(0.3), width: 0.5),
        ),
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text("Absent",
                style: TextStyle(
                    color: _kRed,
                    fontWeight: FontWeight.w700, fontSize: 14)),
            const SizedBox(width: 8),
            const Icon(Icons.cancel_rounded, color: _kRed, size: 22),
          ],
        ),
      ),
      child: GestureDetector(
        onTap: () => _cycleStatus(id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
                color: color.withOpacity(0.25), width: 0.5),
          ),
          child: Row(children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 40, height: 40,
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: Center(
                child: Text(
                  (student["name"] ?? "?").toString()[0].toUpperCase(),
                  style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 15),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(student["name"] ?? "",
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: textPrimary,
                        letterSpacing: -0.2)),
                Text("Roll: ${student["roll"] ?? "-"}",
                    style: TextStyle(
                        fontSize: 11, color: textTertiary)),
              ],
            )),
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              padding: const EdgeInsets.symmetric(
                  horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: color.withOpacity(0.35), width: 0.5),
              ),
              child: Text(status,
                  style: TextStyle(
                      color: color,
                      fontWeight: FontWeight.w700,
                      fontSize: 12)),
            ),
          ]),
        ),
      ),
    );
  }

  // ── Stat chip ───────────────────────────────────────────
  Widget _statChip(String label, int count, Color color,
      Color cardColor, Color borderColor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(0.2), width: 0.5),
        ),
        child: Column(children: [
          Text(count.toString(),
              style: TextStyle(
                  fontSize: 18, fontWeight: FontWeight.w700, color: color)),
          Text(label,
              style: TextStyle(
                  color: color, fontSize: 10, fontWeight: FontWeight.w600)),
        ]),
      ),
    );
  }

  // ── Summary card (analytics) ────────────────────────────
  Widget _summaryCard(String label, String value, Color color,
      Color cardColor, Color borderColor) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: borderColor, width: 0.5),
        ),
        child: Column(children: [
          Text(value,
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w700, color: color)),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.w600),
              textAlign: TextAlign.center),
        ]),
      ),
    );
  }

  // ── Share PDF to WhatsApp (or any app) ─────────────────
  Future<void> _sharePdfToWhatsApp(pw.Document pdf, String fileName) async {
    try {
      final bytes = await pdf.save();
      final dir   = await getTemporaryDirectory();
      final file  = File('${dir.path}/$fileName');
      await file.writeAsBytes(bytes);
      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf')],
        text: 'Attendance Report',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: _kRed,
            content: Text("Share error: $e"),
          ),
        );
      }
    }
  }

  // ── PDF export bottom sheet ─────────────────────────────
  Future<void> _showPdfOptions(pw.Document pdf, String fileName) async {
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 36, height: 4,
                decoration: BoxDecoration(
                  color: Colors.grey.shade300,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                "Export PDF",
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              ListTile(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                tileColor: _kWAGreen.withOpacity(0.07),
                leading: const CircleAvatar(
                  backgroundColor: _kWAGreen,
                  child: Icon(Icons.send_rounded,
                      color: Colors.white, size: 20),
                ),
                title: const Text("Share via WhatsApp",
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text("Send PDF to any WhatsApp chat"),
                onTap: () async {
                  Navigator.pop(context);
                  await _sharePdfToWhatsApp(pdf, fileName);
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                tileColor: _kRed.withOpacity(0.06),
                leading: CircleAvatar(
                  backgroundColor: _kRed.withOpacity(0.12),
                  child: const Icon(Icons.picture_as_pdf_rounded,
                      color: _kRed, size: 20),
                ),
                title: const Text("Print / Save PDF",
                    style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text("Open in PDF viewer or printer"),
                onTap: () async {
                  Navigator.pop(context);
                  await Printing.layoutPdf(
                      onLayout: (_) async => pdf.save());
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Save Attendance ─────────────────────────────────────
  Future<void> saveAttendance(List<QueryDocumentSnapshot> students) async {
    if (_isSaving) return;
    final classSnap   = selectedClass;
    final subjectSnap = selectedSubject;
    final dateStrSnap = selectedDateStr;
    final dateSnap    = selectedDate;
    final attSnap     = Map<String, String>.from(attendance);
    final subjectToSave = subjectSnap == "All" ? "General" : subjectSnap;
    setState(() => _isSaving = true);
    String? errorMsg;
    bool success = false;
    try {
      await UserService.userCollection("attendance")
          .limit(1)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 10),
          onTimeout: () => throw Exception("No internet connection."));
      for (final student in students) {
        if (!mounted) break;
        final id     = student.id;
        final status = attSnap[id] ?? "Present";
        final docId  =
            "${UserService.uid}_${id}_${dateStrSnap}_$subjectToSave";
        await UserService.userCollection("attendance")
            .doc(docId)
            .set({
          "studentId"            : id,
          "studentName"          : student["name"] ?? "",
          "studentRoll"          : student["roll"] ?? "",
          "parentPhone"          : student["phone"] ?? "",
          "class"                : classSnap,
          "subject"              : subjectToSave,
          "status"               : status,
          "date"                 : Timestamp.fromDate(DateTime(
              dateSnap.year, dateSnap.month, dateSnap.day, 12)),
          "dateStr"              : dateStrSnap,
          "attendancePercentage" : 0,
          "userId"               : UserService.uid,
        }, SetOptions(merge: true))
            .timeout(const Duration(seconds: 10),
            onTimeout: () =>
            throw Exception("Write timed out for student $id."));
      }
      success = true;
    } catch (e) {
      errorMsg = e.toString();
    } finally {
      if (mounted) setState(() => _isSaving = false);
      else _isSaving = false;
    }
    if (mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        backgroundColor: success ? _kGreen : _kRed,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        content: Text(success
            ? "Saved for $dateStrSnap ✅ (${students.length} students)"
            : "Error: $errorMsg"),
        duration: const Duration(seconds: 4),
      ));
    }
  }

  Future<void> sendBulkWhatsApp(List<QueryDocumentSnapshot> students) async {
    final absent =
    students.where((s) => attendance[s.id] == "Absent").toList();
    if (absent.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text("No absent students to notify")));
      return;
    }
    int sent = 0;
    for (final student in absent) {
      String phone = (student["phone"] ?? "")
          .toString()
          .replaceAll(RegExp(r'[^0-9]'), '');
      if (phone.isEmpty) continue;
      if (phone.length == 10) phone = "91$phone";
      final subjectLabel =
      selectedSubject == "All" ? "school" : selectedSubject;
      final message = Uri.encodeComponent(
        "Dear Parent, your ward ${student["name"]} "
            "was marked ABSENT on $selectedDateStr "
            "for $subjectLabel in $selectedClass. "
            "Kindly ensure regular attendance.",
      );
      final url = Uri.parse("https://wa.me/+$phone?text=$message");
      if (await canLaunchUrl(url)) {
        await launchUrl(url, mode: LaunchMode.externalApplication);
        sent++;
        await Future.delayed(const Duration(milliseconds: 800));
      }
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text("WhatsApp opened for $sent parent(s)")));
    }
  }

  // ── Generate + export Mark-tab PDF ─────────────────────
  Future<void> generatePDF(List<QueryDocumentSnapshot> students) async {
    try {
      final pdf = pw.Document();
      pdf.addPage(pw.Page(
        pageFormat: PdfPageFormat.a4,
        build: (ctx) => pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#6C63FF'),
                  borderRadius: pw.BorderRadius.circular(8)),
              child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text("Attendance Report",
                        style: pw.TextStyle(
                            fontSize: 20,
                            fontWeight: pw.FontWeight.bold,
                            color: PdfColors.white)),
                    pw.SizedBox(height: 4),
                    pw.Text(
                        "$selectedClass  •  $selectedSubject  •  $selectedDateStr",
                        style: pw.TextStyle(
                            color: PdfColor.fromInt(0xCCFFFFFF),
                            fontSize: 11)),
                  ]),
            ),
            pw.SizedBox(height: 16),
            pw.TableHelper.fromTextArray(
              headers: ["#", "Name", "Roll", "Status"],
              data: students.asMap().entries.map((e) {
                final s = e.value;
                return [
                  (e.key + 1).toString(),
                  s["name"] ?? "",
                  s["roll"]?.toString() ?? "-",
                  attendance[s.id] ?? "Present"
                ];
              }).toList(),
              headerStyle:
              pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
              cellStyle: const pw.TextStyle(fontSize: 9),
              border: pw.TableBorder.all(
                  color: PdfColors.grey300, width: 0.5),
              headerDecoration: pw.BoxDecoration(
                  color: PdfColor.fromHex('#EEEDFE')),
            ),
            pw.SizedBox(height: 16),
            pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
                children: [
                  pw.Text("Present: $presentCount"),
                  pw.Text("Absent: $absentCount"),
                  pw.Text("Leave: $leaveCount"),
                ]),
          ],
        ),
      ));

      await _showPdfOptions(
        pdf,
        "attendance_${selectedClass}_$selectedDateStr.pdf",
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: _kRed, content: Text("PDF error: $e")));
    }
  }

  // ── Generate + export History-tab PDF ──────────────────
  Future<void> generateHistoryPDF(
      List<Map<String, dynamic>> records, String historyClass,
      String dateStr, int p, int a, int l) async {
    try {
      final pdf = pw.Document();
      pdf.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        build: (ctx) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(14),
            decoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#6C63FF'),
                borderRadius: pw.BorderRadius.circular(8)),
            child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text("Attendance History",
                      style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white)),
                  pw.SizedBox(height: 4),
                  pw.Text("$historyClass  •  $dateStr",
                      style: pw.TextStyle(
                          color: PdfColor.fromInt(0xCCFFFFFF),
                          fontSize: 11)),
                ]),
          ),
          pw.SizedBox(height: 16),
          pw.TableHelper.fromTextArray(
            headers: [
              "#", "Name", "Roll", "Subject", "Status", "Attendance %"
            ],
            data: records.asMap().entries.map((e) {
              final d = e.value;
              return [
                (e.key + 1).toString(),
                (d["studentName"]?.toString().trim() ?? "").isEmpty
                    ? "Unknown student" : d["studentName"].toString(),
                d["studentRoll"]?.toString() ?? "-",
                d["subject"] ?? "-",
                d["status"] ?? "-",
                "${(d["attendancePercentage"] as num? ?? 0).toInt()}%"
              ];
            }).toList(),
            headerStyle:
            pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
            border: pw.TableBorder.all(
                color: PdfColors.grey300, width: 0.5),
            headerDecoration: pw.BoxDecoration(
                color: PdfColor.fromHex('#EEEDFE')),
          ),
          pw.SizedBox(height: 16),
          pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                pw.Text("Present: $p"),
                pw.Text("Absent: $a"),
                pw.Text("Leave: $l"),
              ]),
        ],
      ));

      await _showPdfOptions(
        pdf,
        "history_${historyClass}_$dateStr.pdf",
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          backgroundColor: _kRed, content: Text("PDF error: $e")));
    }
  }

  // ══════════════════════════════════════════════════════
  //  TAB 1 — MARK ATTENDANCE
  // ══════════════════════════════════════════════════════
  Widget _buildMarkTab(Color bgColor, Color cardColor, Color borderColor,
      Color textPrimary, Color textSecondary, Color textTertiary) {
    final studentStream = selectedSubject == "All"
        ? UserService.userCollection("students")
        .where("class", isEqualTo: selectedClass)
        .snapshots()
        : UserService.userCollection("students")
        .where("class", isEqualTo: selectedClass)
        .where("subjects", arrayContains: selectedSubject)
        .snapshots();

    return StreamBuilder<QuerySnapshot>(
      stream: studentStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text("Error: ${snapshot.error}"));
        }
        if (!snapshot.hasData) {
          return const Center(
              child: CircularProgressIndicator(color: _kAccent));
        }

        var students = List.of(snapshot.data!.docs)
          ..sort((a, b) {
            final rollA = int.tryParse(a["roll"]?.toString() ?? "") ?? 9999;
            final rollB = int.tryParse(b["roll"]?.toString() ?? "") ?? 9999;
            return rollA.compareTo(rollB);
          });

        if (search.isNotEmpty) {
          students = students
              .where((s) => (s["name"] ?? "")
              .toString()
              .toLowerCase()
              .contains(search))
              .toList();
        }
        for (final s in students) {
          attendance.putIfAbsent(s.id, () => "Present");
        }
        final currentIds = students.map((s) => s.id).toSet();
        attendance.removeWhere((key, _) => !currentIds.contains(key));

        const double bottomBarHeight = 140.0;

        return Stack(children: [
          Column(children: [
            // ── Search bar + All P / All A ──────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: Row(children: [
                Expanded(
                  child: SizedBox(
                    height: 38,
                    child: TextField(
                      controller: searchController,
                      style: TextStyle(color: textPrimary, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: "Search student…",
                        hintStyle:
                        TextStyle(color: textTertiary, fontSize: 13),
                        prefixIcon: Icon(Icons.search_rounded,
                            size: 18, color: textTertiary),
                        suffixIcon: search.isNotEmpty
                            ? IconButton(
                            icon: Icon(Icons.clear_rounded,
                                size: 16, color: textTertiary),
                            onPressed: () {
                              searchController.clear();
                              setState(() => search = "");
                            })
                            : null,
                        filled: true,
                        fillColor: cardColor,
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide:
                            BorderSide(color: borderColor, width: 0.5)),
                        enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide:
                            BorderSide(color: borderColor, width: 0.5)),
                        focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(11),
                            borderSide: const BorderSide(
                                color: _kAccent, width: 1.5)),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                      ),
                      onChanged: (v) =>
                          setState(() => search = v.toLowerCase()),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _miniActionBtn(
                  icon: Icons.check_rounded,
                  color: _kGreen,
                  label: "All P",
                  cardColor: cardColor,
                  borderColor: borderColor,
                  onTap: () => setState(() {
                    for (final s in students) attendance[s.id] = "Present";
                  }),
                ),
                const SizedBox(width: 6),
                _miniActionBtn(
                  icon: Icons.close_rounded,
                  color: _kRed,
                  label: "All A",
                  cardColor: cardColor,
                  borderColor: borderColor,
                  onTap: () => setState(() {
                    for (final s in students) attendance[s.id] = "Absent";
                  }),
                ),
              ]),
            ),

            // ── Swipe hint ─────────────────────────────
            if (students.isNotEmpty)
              Container(
                margin: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                padding:
                const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: _kAccent.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                      color: _kAccent.withOpacity(0.12), width: 0.5),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.swipe_rounded,
                        size: 13, color: _kAccent.withOpacity(0.7)),
                    const SizedBox(width: 6),
                    Text(
                      "→ Present  |  ← Absent  |  Tap: P→A→L",
                      style: TextStyle(
                          fontSize: 11,
                          color: _kAccent.withOpacity(0.8),
                          fontWeight: FontWeight.w500),
                    ),
                  ],
                ),
              ),

            // ── Student list ───────────────────────────
            Expanded(
              child: students.isEmpty
                  ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: _kAccent.withOpacity(0.08),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.people_outline_rounded,
                          size: 48,
                          color: _kAccent.withOpacity(0.4)),
                    ),
                    const SizedBox(height: 16),
                    Text("No students found",
                        style:
                        TextStyle(color: textTertiary, fontSize: 14)),
                  ],
                ),
              )
                  : ListView.builder(
                padding: EdgeInsets.only(
                    top: 4,
                    bottom: bottomBarHeight +
                        MediaQuery.of(context).padding.bottom +
                        8),
                itemCount: students.length,
                itemBuilder: (ctx, i) => _buildSwipeCard(
                  students[i],
                  cardColor,
                  borderColor,
                  textPrimary,
                  textTertiary,
                ),
              ),
            ),
          ]),

          // ── Bottom action bar ──────────────────────────
          Positioned(
            left: 0, right: 0, bottom: 0,
            child: Container(
              decoration: BoxDecoration(
                color: cardColor,
                border: Border(
                    top: BorderSide(color: borderColor, width: 0.5)),
              ),
              padding: EdgeInsets.fromLTRB(
                  16, 10, 16, MediaQuery.of(context).padding.bottom + 14),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Row(children: [
                  _statChip("Present", presentCount, _kGreen,
                      cardColor, borderColor),
                  const SizedBox(width: 6),
                  _statChip("Absent", absentCount, _kRed,
                      cardColor, borderColor),
                  const SizedBox(width: 6),
                  _statChip("Leave", leaveCount, _kAmber,
                      cardColor, borderColor),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: (students.isEmpty || _isSaving)
                            ? null
                            : () => saveAttendance(students),
                        icon: _isSaving
                            ? const SizedBox(
                            width: 16, height: 16,
                            child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white))
                            : const Icon(Icons.save_rounded, size: 16),
                        label: Text(
                            _isSaving ? "Saving…" : "Save",
                            style: const TextStyle(
                                fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _kAccent,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: students.isEmpty
                            ? null
                            : () => generatePDF(students),
                        icon: const Icon(Icons.picture_as_pdf_outlined,
                            size: 16),
                        label: const Text("PDF",
                            style: TextStyle(
                                fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _kRed,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: SizedBox(
                      height: 46,
                      child: ElevatedButton.icon(
                        onPressed: students.isEmpty
                            ? null
                            : () => sendBulkWhatsApp(students),
                        icon: const Icon(Icons.send_rounded, size: 16),
                        label: const Text("Notify",
                            style: TextStyle(
                                fontWeight: FontWeight.w700)),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _kWAGreen,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ),
                ]),
              ]),
            ),
          ),
        ]);
      },
    );
  }

  // ── Mini action button ──────────────────────────────────
  Widget _miniActionBtn({
    required IconData icon,
    required Color color,
    required String label,
    required Color cardColor,
    required Color borderColor,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: () {
        HapticFeedback.lightImpact();
        onTap();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: color.withOpacity(0.08),
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: color.withOpacity(0.25), width: 0.5),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 4),
          Text(label,
              style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700)),
        ]),
      ),
    );
  }

  // ══════════════════════════════════════════════════════
  //  TAB 2 — HISTORY
  // ══════════════════════════════════════════════════════
  Widget _buildHistoryTab(Color bgColor, Color cardColor, Color borderColor,
      Color textPrimary, Color textSecondary, Color textTertiary) {
    final startOfDay =
    DateTime(selectedDate.year, selectedDate.month, selectedDate.day);
    final endOfDay = startOfDay.add(const Duration(days: 1));

    return StreamBuilder<QuerySnapshot>(
      stream: _historyStream(startOfDay, endOfDay),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Center(child: Text("Error: ${snapshot.error}"));
        }
        if (!snapshot.hasData) {
          return const Center(
              child: CircularProgressIndicator(color: _kAccent));
        }

        return StreamBuilder<QuerySnapshot>(
          stream: _historyStudentsStream,
          builder: (context, studentSnap) {
            if (studentSnap.hasError) {
              return Center(child: Text("Unable to load student details: ${studentSnap.error}"));
            }
            if (!studentSnap.hasData) {
              return const Center(
                  child: CircularProgressIndicator(color: _kAccent));
            }

            final students = <String, Map<String, dynamic>>{
              for (final student in studentSnap.data!.docs)
                student.id: Map<String, dynamic>.from(student.data() as Map),
            };
            final resolved = <String, Map<String, dynamic>>{
              for (final doc in snapshot.data!.docs)
                doc.id: _currentAttendanceDetails(doc, students),
            };
            final docs = List.of(snapshot.data!.docs)
              ..sort((a, b) {
                final rollA = int.tryParse(
                    resolved[a.id]!["studentRoll"]?.toString() ?? "") ?? 9999;
                final rollB = int.tryParse(
                    resolved[b.id]!["studentRoll"]?.toString() ?? "") ?? 9999;
                return rollA.compareTo(rollB);
              });

            final Map<String, List<QueryDocumentSnapshot>> byStudentId = {};
            for (final doc in docs) {
              final sid = _historyStudentId(doc);
              byStudentId.putIfAbsent(sid, () => []).add(doc);
            }
            // Percentages match the selected date/subject records in both
            // the History screen and the PDF (not an all-time statistic).
            for (final doc in docs) {
              final records = byStudentId[_historyStudentId(doc)]!;
              final present = records.where((record) =>
              (record.data() as Map)["status"] == "Present").length;
              resolved[doc.id]!["attendancePercentage"] = records.isEmpty
                  ? 0.0 : present / records.length * 100;
            }
            final p = docs
                .where((d) => (d.data() as Map)["status"] == "Present")
                .length;
            final a = docs
                .where((d) => (d.data() as Map)["status"] == "Absent")
                .length;
            final l = docs
                .where((d) => (d.data() as Map)["status"] == "Leave")
                .length;

            return Column(children: [
              if (docs.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                  child: Row(children: [
                    _statChip("Present", p, _kGreen, cardColor, borderColor),
                    const SizedBox(width: 6),
                    _statChip("Absent", a, _kRed, cardColor, borderColor),
                    const SizedBox(width: 6),
                    _statChip("Leave", l, _kAmber, cardColor, borderColor),
                  ]),
                ),

              Expanded(
                child: docs.isEmpty
                    ? Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: _kAccent.withOpacity(0.08),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(Icons.history_rounded,
                            size: 48, color: _kAccent.withOpacity(0.4)),
                      ),
                      const SizedBox(height: 16),
                      Text("No records for this date",
                          style:
                          TextStyle(color: textTertiary, fontSize: 14)),
                    ],
                  ),
                )
                    : ListView.builder(
                  padding: EdgeInsets.fromLTRB(
                      16, 10, 16,
                      MediaQuery.of(context).padding.bottom + 80),
                  itemCount: docs.length,
                  itemBuilder: (ctx, i) {
                    final doc    = docs[i];
                    final data   = resolved[doc.id]!;
                    final status = (data["status"] as String?) ?? "Present";
                    final pct    = (data["attendancePercentage"] as num).toDouble();
                    final color  = _statusColor(status);
                    final rawName = data["studentName"]?.toString().trim() ?? "";
                    final name   = rawName.isEmpty ? "Unknown student" : rawName;
                    final roll   = data["studentRoll"]?.toString() ?? "-";

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: color.withOpacity(0.2), width: 0.5),
                      ),
                      child: Row(children: [
                        CircleAvatar(
                          radius: 20,
                          backgroundColor: color.withOpacity(0.12),
                          child: Text(
                            name[0].toUpperCase(),
                            style: TextStyle(
                                color: color,
                                fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Column(
                                crossAxisAlignment:
                                CrossAxisAlignment.start,
                                children: [
                                  Text(name,
                                      style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14,
                                          color: textPrimary,
                                          letterSpacing: -0.2)),
                                  const SizedBox(height: 2),
                                  Text(
                                      "Roll: $roll  •  ${data["subject"] ?? "-"}",
                                      style: TextStyle(
                                          fontSize: 11,
                                          color: textTertiary)),
                                  const SizedBox(height: 6),
                                  ClipRRect(
                                    borderRadius:
                                    BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value:
                                      (pct / 100).clamp(0.0, 1.0),
                                      minHeight: 5,
                                      backgroundColor:
                                      _kAccent.withOpacity(0.08),
                                      valueColor:
                                      AlwaysStoppedAnimation(
                                          _pctColor(pct)),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text("${pct.toInt()}% selected",
                                      style: TextStyle(
                                          fontSize: 10,
                                          color: _pctColor(pct),
                                          fontWeight: FontWeight.w600)),
                                ])),
                        const SizedBox(width: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.10),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                                color: color.withOpacity(0.3), width: 0.5),
                          ),
                          child: Text(status,
                              style: TextStyle(
                                  color: color,
                                  fontWeight: FontWeight.w700,
                                  fontSize: 12)),
                        ),
                      ]),
                    );
                  },
                ),
              ),

              if (docs.isNotEmpty)
                Container(
                  padding: EdgeInsets.fromLTRB(
                      16, 10, 16,
                      MediaQuery.of(context).padding.bottom + 16),
                  decoration: BoxDecoration(
                    color: cardColor,
                    border: Border(
                        top: BorderSide(color: borderColor, width: 0.5)),
                  ),
                  child: SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      onPressed: () =>
                          generateHistoryPDF(
                              docs.map((doc) => Map<String, dynamic>.of(
                                  resolved[doc.id]!)).toList(),
                              selectedClass, selectedDateStr, p, a, l),
                      icon: const Icon(Icons.picture_as_pdf_outlined),
                      label: const Text("Export PDF Report",
                          style: TextStyle(
                              fontSize: 15, fontWeight: FontWeight.w700)),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _kAccent,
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

  Stream<QuerySnapshot> _historyStream(
      DateTime startOfDay, DateTime endOfDay) {
    var query = UserService.userCollection("attendance")
        .where("class", isEqualTo: selectedClass)
        .where("date",
        isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
        .where("date", isLessThan: Timestamp.fromDate(endOfDay));
    if (selectedSubject != "All") {
      query = query.where("subject", isEqualTo: selectedSubject);
    }
    return query.snapshots();
  }

  // ══════════════════════════════════════════════════════
  //  TAB 3 — ANALYTICS
  // ══════════════════════════════════════════════════════
  Widget _buildAnalyticsTab(Color bgColor, Color cardColor,
      Color borderColor, Color textPrimary, Color textSecondary,
      Color textTertiary) {
    return StreamBuilder<QuerySnapshot>(
      stream: UserService.userCollection("students")
          .where("class", isEqualTo: analyticsClass)
          .snapshots(),
      builder: (context, studentsSnap) {
        if (studentsSnap.hasError) {
          return Center(child: Text("Error: ${studentsSnap.error}"));
        }
        if (!studentsSnap.hasData) {
          return const Center(
              child: CircularProgressIndicator(color: _kAccent));
        }
        final studentDocs = studentsSnap.data!.docs;
        if (studentDocs.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    color: _kAccent.withOpacity(0.08),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.analytics_rounded,
                      size: 48, color: _kAccent.withOpacity(0.4)),
                ),
                const SizedBox(height: 16),
                Text("No students in this class",
                    style:
                    TextStyle(color: textTertiary, fontSize: 14)),
              ],
            ),
          );
        }

        return StreamBuilder<QuerySnapshot>(
          stream: UserService.userCollection("attendance")
              .where("class", isEqualTo: analyticsClass)
              .snapshots(),
          builder: (context, attSnap) {
            if (attSnap.hasError) {
              return Center(child: Text("Error: ${attSnap.error}"));
            }
            if (!attSnap.hasData) {
              return const Center(
                  child: CircularProgressIndicator(color: _kAccent));
            }

            final Map<String, List<QueryDocumentSnapshot>> byStudent = {};
            for (final doc in attSnap.data!.docs) {
              final sid =
                  (doc.data() as Map<String, dynamic>)["studentId"]
                  as String? ?? "";
              byStudent.putIfAbsent(sid, () => []).add(doc);
            }

            final List<_StudentAnalytics> data = [];
            for (final student in studentDocs) {
              final records = byStudent[student.id] ?? [];
              final total   = records.length;
              final present = records
                  .where((d) =>
              (d.data() as Map)["status"] == "Present")
                  .length;
              final absent = records
                  .where(
                      (d) => (d.data() as Map)["status"] == "Absent")
                  .length;
              final leave = records
                  .where(
                      (d) => (d.data() as Map)["status"] == "Leave")
                  .length;
              final double pct =
              total == 0 ? 0 : (present / total) * 100;
              data.add(_StudentAnalytics(
                name: (student["name"] ?? "Unknown").toString(),
                total: total,
                present: present,
                absent: absent,
                leave: leave,
                percentage: pct,
              ));
            }
            data.sort((a, b) => b.percentage.compareTo(a.percentage));

            final double avg = data.isEmpty
                ? 0
                : data
                .map((s) => s.percentage)
                .reduce((a, b) => a + b) /
                data.length;
            final int lowCount =
                data.where((s) => s.percentage < 75).length;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(
                  16, 16, 16,
                  MediaQuery.of(context).padding.bottom + 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: _kAccent,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Row(children: [
                      Expanded(
                          child: Column(
                              crossAxisAlignment:
                              CrossAxisAlignment.start,
                              children: [
                                const Text("CLASS ATTENDANCE",
                                    style: TextStyle(
                                        color: Colors.white60,
                                        fontSize: 10,
                                        fontWeight: FontWeight.w600,
                                        letterSpacing: 0.8)),
                                const SizedBox(height: 4),
                                Text("${avg.toStringAsFixed(1)}%",
                                    style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 32,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.5)),
                                Text(analyticsClass,
                                    style: const TextStyle(
                                        color: Colors.white60,
                                        fontSize: 12)),
                              ])),
                      Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text("${data.length}",
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700)),
                            const Text("Students",
                                style: TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12)),
                          ]),
                    ]),
                  ),

                  const SizedBox(height: 14),

                  Row(children: [
                    _summaryCard("Total", "${data.length}",
                        _kAccent, cardColor, borderColor),
                    const SizedBox(width: 8),
                    _summaryCard("Avg %",
                        "${avg.toStringAsFixed(1)}%",
                        _kGreen, cardColor, borderColor),
                    const SizedBox(width: 8),
                    _summaryCard("Below 75%", "$lowCount",
                        _kRed, cardColor, borderColor),
                  ]),

                  const SizedBox(height: 20),

                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text("Student Performance",
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: textPrimary,
                              letterSpacing: -0.2)),
                      Row(children: [
                        Container(
                            width: 7, height: 7,
                            decoration: const BoxDecoration(
                                color: _kGreen,
                                shape: BoxShape.circle)),
                        const SizedBox(width: 4),
                        const Text("Live",
                            style: TextStyle(
                                fontSize: 11,
                                color: _kGreen,
                                fontWeight: FontWeight.w600)),
                      ]),
                    ],
                  ),

                  const SizedBox(height: 12),

                  ...data.asMap().entries.map((e) {
                    final i   = e.key;
                    final s   = e.value;
                    final col = _pctColor(s.percentage);

                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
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
                                  : _kAccent.withOpacity(0.10),
                              shape: BoxShape.circle,
                            ),
                            child: Center(
                                child: Text("${i + 1}",
                                    style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: i < 3
                                            ? Colors.white
                                            : textSecondary))),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                              child: Text(s.name,
                                  style: TextStyle(
                                      fontWeight: FontWeight.w700,
                                      fontSize: 14,
                                      color: textPrimary,
                                      letterSpacing: -0.2))),
                          Text(
                              "${s.percentage.toStringAsFixed(1)}%",
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 15,
                                  color: col)),
                        ]),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (s.percentage / 100).clamp(0.0, 1.0),
                            minHeight: 6,
                            backgroundColor: _kAccent.withOpacity(0.08),
                            valueColor: AlwaysStoppedAnimation(col),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(children: [
                          _chip("${s.total} days", _kAccent),
                          const SizedBox(width: 6),
                          _chip("P: ${s.present}", _kGreen),
                          const SizedBox(width: 6),
                          _chip("A: ${s.absent}",
                              s.absent > 0 ? _kRed : _kAmber),
                          if (s.percentage < 75) ...[
                            const Spacer(),
                            const Text("⚠️ Alert",
                                style: TextStyle(
                                    fontSize: 11,
                                    color: _kRed,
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

  // ══════════════════════════════════════════════════════
  //  BUILD
  // ══════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor     = isDark ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);
    final cardColor   = isDark ? const Color(0xFF1C1C2E) : Colors.white;
    final borderColor = isDark
        ? Colors.white.withOpacity(0.07)
        : const Color(0xFF6C63FF).withOpacity(0.10);
    final textPrimary   = isDark ? Colors.white : const Color(0xFF1A1A2E);
    final textSecondary = isDark ? Colors.white60 : const Color(0xFF6B7280);
    final textTertiary  = isDark ? Colors.white30 : const Color(0xFF9CA3AF);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: _kAccent,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        systemOverlayStyle: SystemUiOverlayStyle.light,
        title: const Text("Attendance",
            style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 17,
                letterSpacing: -0.3)),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(148), // ← FIXED: was 96
          child: Column(
            mainAxisSize: MainAxisSize.min,           // ← FIXED: added
            children: [
              // Row 1 — Class + Subject dropdowns
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
                child: Row(children: [
                  Expanded(child: _drop<String>(
                    value: selectedClass,
                    items: classes,
                    onChanged: (v) => setState(() {
                      selectedClass = v!;
                      attendance.clear();
                    }),
                  )),
                  const SizedBox(width: 8),
                  Expanded(child: _drop<String>(
                    value: selectedSubject,
                    items: subjects,
                    onChanged: (v) => setState(() {
                      selectedSubject = v!;
                      attendance.clear();
                    }),
                  )),
                ]),
              ),
              // Row 2 — Date chip + Analytics class dropdown
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 6),
                child: Row(children: [
                  _datechip(),
                  const Spacer(),
                  AnimatedBuilder(
                    animation: _tabController,
                    builder: (_, __) {
                      if (_tabController.index != 2) {
                        return const SizedBox.shrink();
                      }
                      return SizedBox(
                        width: 160,
                        child: _drop<String>(
                          value: analyticsClass,
                          items: classes,
                          onChanged: (v) =>
                              setState(() => analyticsClass = v!),
                        ),
                      );
                    },
                  ),
                ]),
              ),
              // Row 3 — TabBar
              TabBar(
                controller: _tabController,
                indicatorColor: Colors.white,
                indicatorWeight: 3,
                labelColor: Colors.white,
                unselectedLabelColor: Colors.white60,
                labelPadding: EdgeInsets.zero,        // ← FIXED: tighter tabs
                tabs: const [
                  Tab(icon: Icon(Icons.edit_note_rounded, size: 18),
                      text: "Mark"),
                  Tab(icon: Icon(Icons.history_rounded, size: 18),
                      text: "History"),
                  Tab(icon: Icon(Icons.analytics_rounded, size: 18),
                      text: "Analytics"),
                ],
              ),
            ],
          ),
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildMarkTab(bgColor, cardColor, borderColor, textPrimary,
              textSecondary, textTertiary),
          _buildHistoryTab(bgColor, cardColor, borderColor, textPrimary,
              textSecondary, textTertiary),
          _buildAnalyticsTab(bgColor, cardColor, borderColor, textPrimary,
              textSecondary, textTertiary),
        ],
      ),
    );
  }
}

class _StudentAnalytics {
  final String name;
  final int    total, present, absent, leave;
  final double percentage;
  const _StudentAnalytics({
    required this.name, required this.total, required this.present,
    required this.absent, required this.leave, required this.percentage,
  });
}
