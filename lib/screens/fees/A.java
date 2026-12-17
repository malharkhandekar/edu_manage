import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../services/user_services.dart';

// ── Constants ─────────────────────────────────────────────
const _kClasses = [
  'Class 1','Class 2','Class 3','Class 4','Class 5',
  'Class 6','Class 7','Class 8','Class 9','Class 10',
];
const _kMonths = [
  'January','February','March','April','May','June',
  'July','August','September','October','November','December',
];

const _cGreen  = Color(0xFF1B8A5A);
const _cRed    = Color(0xFFD94040);
const _cAmber  = Color(0xFFF59E0B);
const _cBlue   = Color(0xFF2563EB);
const _cBg     = Color(0xFFF6F7FB);
const _cCard   = Colors.white;

// ════════════════════════════════════════════════════════════
class FeesScreen extends StatefulWidget {
  const FeesScreen({super.key});
  @override
  State<FeesScreen> createState() => _FeesScreenState();
}

class _FeesScreenState extends State<FeesScreen>
    with SingleTickerProviderStateMixin {

  String _cls   = 'Class 1';
  int    _month = DateTime.now().month;
  int    _year  = DateTime.now().year;
  late   TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  // ── Firestore helpers ─────────────────────────────────────

  Future<QueryDocumentSnapshot<Map<String,dynamic>>?> _feeDoc(
      String sid) async {
    final q = await UserService.userCollection('fees')
        .where('studentId', isEqualTo: sid)
        .where('month',     isEqualTo: _month)
        .where('year',      isEqualTo: _year)
        .limit(1)
        .get();
    return q.docs.isEmpty
        ? null
        : q.docs.first as QueryDocumentSnapshot<Map<String,dynamic>>;
  }

  Future<void> _pay({
    required String sid,
    required List<String> chosenSubjects,
    required Map<String,int> subFees,
    required int amount,
    required int currPending,
  }) async {
    final totalFee = subFees.values.fold(0, (a, b) => a + b);
    final doc      = await _feeDoc(sid);

    if (doc != null) {
      final prev   = List<String>.from(doc['paidSubjects'] ?? []);
      final merged = <String>{...prev, ...chosenSubjects}.toList();
      final prevPd = (doc['paidAmount'] as num?)?.toInt() ?? 0;
      final newPd  = prevPd + amount;
      await doc.reference.update({
        'paidSubjects': merged,
        'paidAmount':   newPd,
        'status': newPd >= totalFee ? 'Paid' : 'Partial',
        'date':   DateTime.now(),
      });
    } else {
      await UserService.userCollection('fees').add({
        'studentId':    sid,
        'month':        _month,
        'year':         _year,
        'paidSubjects': chosenSubjects,
        'paidAmount':   amount,
        'userId':       UserService.uid,
        'status': amount >= totalFee ? 'Paid' : 'Partial',
        'date':   DateTime.now(),
      });
    }

    await UserService.userCollection('students').doc(sid)
        .update({'pendingFees': (currPending - amount).clamp(0, 999999)});
  }

  Future<void> _undo({
    required String sid,
    required int paid,
    required int currPending,
  }) async {
    final doc = await _feeDoc(sid);
    if (doc == null) return;
    await doc.reference.delete();
    await UserService.userCollection('students').doc(sid)
        .update({'pendingFees': currPending + paid});
  }

  // ── Pay Bottom Sheet ──────────────────────────────────────

  void _showPaySheet(BuildContext ctx, Map<String,dynamic> r) {
    final sid         = r['id']           as String;
    final name        = r['name']         as String;
    final subjects    = r['subjects']     as List<String>;
    final subFees     = r['subjectFees']  as Map<String,int>;
    final alreadyPaid = r['paidSubjects'] as List<String>;
    final pending     = r['pendingFees']  as int;
    final totalFee    = r['totalFee']     as int;
    final unpaid      = subjects
        .where((s) => !alreadyPaid.contains(s)).toList();

    final chosen  = <String>[];
    bool  saving  = false;
    final amtCtrl = TextEditingController(
        text: pending > 0 ? '$pending' : '');

    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(builder: (bCtx, bSet) {
        final entered   = int.tryParse(amtCtrl.text) ?? 0;
        final remaining = (pending - entered).clamp(0, 999999);

        return Padding(
          padding: EdgeInsets.only(
              bottom: MediaQuery.of(bCtx).viewInsets.bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(bCtx).size.height * 0.90,
            ),
            child: Container(
              decoration: const BoxDecoration(
                color: _cCard,
                borderRadius: BorderRadius.vertical(
                    top: Radius.circular(24)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [

                          // Handle bar
                          Center(
                            child: Container(
                              width: 40, height: 4,
                              decoration: BoxDecoration(
                                color: Colors.grey.shade300,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),

                          // Header
                          Row(children: [
                            CircleAvatar(
                              radius: 22,
                              backgroundColor: _cGreen.withOpacity(0.12),
                              child: Text(
                                name.isNotEmpty
                                    ? name[0].toUpperCase()
                                    : '?',
                                style: const TextStyle(
                                    color: _cGreen,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 18),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name, style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16)),
                                Text(
                                  '${_kMonths[_month-1]} $_year  ·  Total ₹$totalFee',
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade500),
                                ),
                              ],
                            )),
                          ]),

                          const SizedBox(height: 20),

                          // Already paid chips
                          if (alreadyPaid.isNotEmpty) ...[
                            Text('Already paid',
                                style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey.shade500,
                                    fontWeight: FontWeight.w600)),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6, runSpacing: 4,
                              children: alreadyPaid.map((s) => Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: _cGreen.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(20),
                                  border: Border.all(
                                      color: _cGreen.withOpacity(0.3)),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.check,
                                        size: 12, color: _cGreen),
                                    const SizedBox(width: 4),
                                    Text(s, style: const TextStyle(
                                        fontSize: 12, color: _cGreen,
                                        fontWeight: FontWeight.w600)),
                                  ],
                                ),
                              )).toList(),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Subject checkboxes for unpaid
                          if (unpaid.isNotEmpty) ...[
                            Text('Select subjects to pay',
                                style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                    fontWeight: FontWeight.w600)),
                            const SizedBox(height: 8),
                            ...unpaid.map((s) {
                              final fee = subFees[s] ?? 0;
                              final sel = chosen.contains(s);
                              return GestureDetector(
                                onTap: () => bSet(() {
                                  sel
                                      ? chosen.remove(s)
                                      : chosen.add(s);
                                  final auto = chosen.fold(
                                      0,
                                          (a, x) => a + (subFees[x] ?? 0));
                                  if (auto > 0) {
                                    amtCtrl.text = '$auto';
                                  }
                                }),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                  decoration: BoxDecoration(
                                    color: sel
                                        ? _cGreen.withOpacity(0.08)
                                        : Colors.grey.shade50,
                                    borderRadius:
                                    BorderRadius.circular(12),
                                    border: Border.all(
                                      color: sel
                                          ? _cGreen.withOpacity(0.4)
                                          : Colors.grey.shade200,
                                    ),
                                  ),
                                  child: Row(children: [
                                    Icon(
                                      sel
                                          ? Icons.check_box_rounded
                                          : Icons.check_box_outline_blank_rounded,
                                      color: sel
                                          ? _cGreen
                                          : Colors.grey.shade400,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(s,
                                          style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                              color: sel
                                                  ? _cGreen
                                                  : Colors.black87)),
                                    ),
                                    Text('₹$fee',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 14,
                                            color: sel
                                                ? _cGreen
                                                : Colors.black54)),
                                  ]),
                                ),
                              );
                            }),
                            const SizedBox(height: 12),
                          ],

                          // Amount input
                          Text('Amount received',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade600,
                                  fontWeight: FontWeight.w600)),
                          const SizedBox(height: 8),

                          Container(
                            decoration: BoxDecoration(
                              color: _cGreen.withOpacity(0.06),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: _cGreen.withOpacity(0.3),
                                  width: 1.5),
                            ),
                            child: TextField(
                              controller: amtCtrl,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              onChanged: (_) => bSet(() {}),
                              style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.bold,
                                  color: _cGreen),
                              decoration: const InputDecoration(
                                prefixText: '₹  ',
                                prefixStyle: TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.bold,
                                    color: _cGreen),
                                hintText: '0',
                                hintStyle:
                                TextStyle(color: Colors.black26),
                                border: InputBorder.none,
                                contentPadding: EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 14),
                              ),
                            ),
                          ),

                          if (entered > 0) ...[
                            const SizedBox(height: 8),
                            Row(
                              mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                              children: [
                                _infoChip('Paying ₹$entered', _cGreen),
                                _infoChip(
                                    remaining == 0
                                        ? 'Fully Cleared ✓'
                                        : 'Remaining ₹$remaining',
                                    remaining == 0
                                        ? _cGreen
                                        : _cAmber),
                              ],
                            ),
                          ],

                          const SizedBox(height: 8),
                        ],
                      ),
                    ),
                  ),

                  // Confirm button
                  Padding(
                    padding:
                    const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed:
                        (entered <= 0 || saving) ? null : () async {
                          bSet(() => saving = true);
                          await _pay(
                            sid:            sid,
                            chosenSubjects: List.of(chosen),
                            subFees:        subFees,
                            amount:         entered,
                            currPending:    pending,
                          );
                          if (mounted) Navigator.pop(bCtx);
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: entered > 0
                              ? _cGreen
                              : Colors.grey.shade300,
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius:
                              BorderRadius.circular(14)),
                        ),
                        child: saving
                            ? const SizedBox(
                            width: 20, height: 20,
                            child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2))
                            : const Text('Confirm Payment',
                            style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold)),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      }),
    );
  }

  // ── PDF ───────────────────────────────────────────────────

  Future<void> _pdf(List<Map<String,dynamic>> rows) async {
    final doc    = pw.Document();
    final mlabel = _kMonths[_month - 1];

    // Summary numbers
    final paid           = rows.where((r) => r['status'] == 'Paid').length;
    final part           = rows.where((r) => r['status'] == 'Partial').length;
    final unp            = rows.where((r) => r['status'] == 'Unpaid').length;
    final coll           = rows.fold<int>(0, (a, r) => a + (r['paidAmount']  as int));
    final totalDiscount  = rows.fold<int>(0, (a, r) => a + (r['discount']    as int));
    final totalFinalFee  = rows.fold<int>(0, (a, r) => a + (r['finalFee']    as int));
    final totalRemaining = rows.fold<int>(0, (a, r) => a + (r['pendingFees'] as int));

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (_) => [

        // ── Header ────────────────────────────────────────
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromHex('#1B8A5A'),
            borderRadius: pw.BorderRadius.circular(8),
          ),
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Fee Report',
                      style: pw.TextStyle(
                          fontSize: 20,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white)),
                  pw.SizedBox(height: 4),
                  pw.Text('$_cls  •  $mlabel $_year',
                      style: pw.TextStyle(
                          color: PdfColor.fromInt(0xCCFFFFFF),
                          fontSize: 11)),
                ],
              ),
              pw.Text(
                'Generated: ${DateFormat('dd MMM yyyy').format(DateTime.now())}',
                style: pw.TextStyle(
                    color: PdfColor.fromInt(0xCCFFFFFF), fontSize: 9)),
            ],
          ),
        ),
        pw.SizedBox(height: 14),

        // ── Summary boxes row 1 ───────────────────────────
        pw.Row(children: [
          _pBox('Total Students', '${rows.length}', PdfColor.fromHex('#2563EB')),
          pw.SizedBox(width: 6),
          _pBox('Fully Paid',     '$paid',          PdfColor.fromHex('#1B8A5A')),
          pw.SizedBox(width: 6),
          _pBox('Partial',        '$part',          PdfColor.fromHex('#F59E0B')),
          pw.SizedBox(width: 6),
          _pBox('Unpaid',         '$unp',           PdfColor.fromHex('#D94040')),
        ]),
        pw.SizedBox(height: 6),

        // ── Summary boxes row 2 ───────────────────────────
        pw.Row(children: [
          _pBox('Collected',  'Rs.$coll',           PdfColor.fromHex('#1B8A5A')),
          pw.SizedBox(width: 6),
          _pBox('Discount',   'Rs.$totalDiscount',  PdfColor.fromHex('#F59E0B')),
          pw.SizedBox(width: 6),
          _pBox('Final Fees', 'Rs.$totalFinalFee',  PdfColor.fromHex('#2563EB')),
          pw.SizedBox(width: 6),
          _pBox('Remaining',  'Rs.$totalRemaining', PdfColor.fromHex('#D94040')),
        ]),
        pw.SizedBox(height: 16),

        // ── Main table ────────────────────────────────────
        pw.TableHelper.fromTextArray(
          headers: [
            '#', 'Name', 'Roll',
            'Orig. Fee', 'Discount', 'Final Fee',
            'Paid', 'Remaining',
            'Paid Subjects', 'Due Subjects',
            'Status',
          ],
          data: rows.asMap().entries.map((e) {
            final r        = e.value;
            final allSubs  = r['subjects']     as List<String>;
            final paidSubs = r['paidSubjects'] as List<String>;
            final dueSubs  = allSubs
                .where((s) => !paidSubs.contains(s))
                .toList();
            return [
              '${e.key + 1}',
              r['name'],
              r['roll'].toString(),
              'Rs.${r["totalFee"]}',
              'Rs.${r["discount"]}',
              'Rs.${r["finalFee"]}',
              'Rs.${r["paidAmount"]}',
              'Rs.${r["pendingFees"]}',
              paidSubs.isEmpty ? '-' : paidSubs.join(', '),
              dueSubs.isEmpty  ? '-' : dueSubs.join(', '),
              r['status'],
            ];
          }).toList(),
          headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold, fontSize: 7),
          cellStyle: const pw.TextStyle(fontSize: 7),
          columnWidths: {
            0:  const pw.FixedColumnWidth(18),
            1:  const pw.FixedColumnWidth(52),
            2:  const pw.FixedColumnWidth(22),
            3:  const pw.FixedColumnWidth(38),
            4:  const pw.FixedColumnWidth(38),
            5:  const pw.FixedColumnWidth(38),
            6:  const pw.FixedColumnWidth(30),
            7:  const pw.FixedColumnWidth(38),
            8:  const pw.FixedColumnWidth(60),
            9:  const pw.FixedColumnWidth(60),
            10: const pw.FixedColumnWidth(32),
          },
          border: pw.TableBorder.all(
              color: PdfColors.grey300, width: 0.5),
          headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#E6F7F0')),
          cellAlignments: {
            0:  pw.Alignment.center,
            2:  pw.Alignment.center,
            10: pw.Alignment.center,
          },
        ),
      ],
    ));

    await Printing.layoutPdf(
      onLayout: (_) async => doc.save(),
      name: 'Fees_${_cls}_${mlabel}_$_year.pdf',
    );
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
              style: pw.TextStyle(
                  color: PdfColors.white, fontSize: 8)),
          pw.SizedBox(height: 2),
          pw.Text(v,
              style: pw.TextStyle(
                  color: PdfColors.white,
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold)),
        ],
      ),
    ),
  );

  // ═══════════════════════════════════════════════════════
  //  BUILD
  // ═══════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _cBg,
      appBar: AppBar(
        backgroundColor: _cGreen,
        foregroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        title: const Text('Fee Management',
            style: TextStyle(
                fontWeight: FontWeight.bold, fontSize: 17)),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          indicatorWeight: 3,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          tabs: const [
            Tab(icon: Icon(Icons.people_outline, size: 18),
                text: 'Students'),
            Tab(icon: Icon(Icons.bar_chart_outlined, size: 18),
                text: 'Summary'),
          ],
        ),
      ),

      body: Column(children: [

        // ── Filter bar ───────────────────────────────────
        Container(
          color: _cGreen,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 14),
          child: Row(children: [
            Expanded(child: _filterDrop<String>(
              value: _cls,
              items: _kClasses
                  .map((c) =>
                  DropdownMenuItem(value: c, child: Text(c)))
                  .toList(),
              onChanged: (v) => setState(() => _cls = v!),
            )),
            const SizedBox(width: 8),
            Expanded(child: _filterDrop<int>(
              value: _month,
              items: List.generate(
                  12,
                      (i) => DropdownMenuItem(
                      value: i + 1,
                      child: Text(_kMonths[i].substring(0, 3)))),
              onChanged: (v) => setState(() => _month = v!),
            )),
            const SizedBox(width: 8),
            Expanded(child: _filterDrop<int>(
              value: _year,
              items: [2023, 2024, 2025, 2026, 2027]
                  .map((y) => DropdownMenuItem(
                  value: y, child: Text('$y')))
                  .toList(),
              onChanged: (v) => setState(() => _year = v!),
            )),
          ]),
        ),

        // ── Data ─────────────────────────────────────────
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: UserService.userCollection('students')
                .where('class', isEqualTo: _cls)
                .snapshots(),
            builder: (ctx, ss) {
              if (!ss.hasData) {
                return const Center(
                    child: CircularProgressIndicator(
                        color: _cGreen));
              }

              final students = List.of(ss.data!.docs)
                ..sort((a, b) =>
                    (a['name']?.toString() ?? '')
                        .toLowerCase()
                        .compareTo((b['name']?.toString() ?? '')
                        .toLowerCase()));

              if (students.isEmpty) {
                return Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.people_outline,
                          size: 64, color: Colors.grey.shade300),
                      const SizedBox(height: 12),
                      Text('No students in $_cls',
                          style: TextStyle(
                              fontSize: 15,
                              color: Colors.grey.shade400)),
                    ],
                  ),
                );
              }

              return StreamBuilder<QuerySnapshot>(
                stream: UserService.userCollection('fees')
                    .where('month', isEqualTo: _month)
                    .where('year',  isEqualTo: _year)
                    .snapshots(),
                builder: (ctx, fs) {
                  if (!fs.hasData) {
                    return const Center(
                        child: CircularProgressIndicator(
                            color: _cGreen));
                  }

                  final feeMap = <String, Map<String, dynamic>>{
                    for (final d in fs.data!.docs)
                      (d['studentId'] as String):
                      d.data() as Map<String, dynamic>,
                  };

                  final rows = students.map((s) {
                    final sd  = s.data() as Map<String, dynamic>;
                    final sub = List<String>.from(
                        sd['subjects'] ?? []);
                    final sf  = (sd['subjectFees'] as Map?)
                        ?.map((k, v) => MapEntry(
                        k.toString(), (v as num).toInt())) ??
                        <String, int>{};
                    final tot      = sf.values.fold(0, (a, b) => a + b);
                    // ── NEW: pull discount & finalFee from student doc ──
                    final disc     = (sd['discount'] as num?)?.toInt() ?? 0;
                    final finalFee = (sd['fees']     as num?)?.toInt() ?? tot;
                    final fd       = feeMap[s.id];
                    final ps       = fd != null
                        ? List<String>.from(fd['paidSubjects'] ?? [])
                        : <String>[];
                    final paid     = (fd?['paidAmount'] as num?)?.toInt() ?? 0;
                    final st       = fd?['status'] as String? ?? 'Unpaid';
                    final pend     = (sd['pendingFees'] as num?)?.toInt() ?? finalFee;
                    return {
                      'id':           s.id,
                      'name':         sd['name']?.toString() ?? '',
                      'roll':         sd['roll']?.toString() ?? '-',
                      'subjects':     sub,
                      'subjectFees':  sf,
                      'totalFee':     tot,
                      'discount':     disc,      // ← NEW
                      'finalFee':     finalFee,  // ← NEW
                      'paidSubjects': ps,
                      'paidAmount':   paid,
                      'status':       st,
                      'pendingFees':  pend,
                    };
                  }).toList();

                  // Summary numbers
                  final paidN   = rows.where((r) => r['status'] == 'Paid').length;
                  final partN   = rows.where((r) => r['status'] == 'Partial').length;
                  final unpaidN = rows.where((r) => r['status'] == 'Unpaid').length;
                  final collN   = rows.fold<int>(0, (a, r) => a + (r['paidAmount']  as int));
                  final dueN    = rows.fold<int>(0, (a, r) => a + (r['pendingFees'] as int));

                  return TabBarView(
                    controller: _tabs,
                    children: [

                      // ── TAB 1: Students list ─────────
                      _StudentTab(
                        rows:    rows,
                        paidN:   paidN,
                        partN:   partN,
                        unpaidN: unpaidN,
                        collN:   collN,
                        onPay:   (r) => _showPaySheet(ctx, r),
                        onUndo:  (r) => _undo(
                          sid:         r['id']          as String,
                          paid:        r['paidAmount']  as int,
                          currPending: r['pendingFees'] as int,
                        ),
                      ),

                      // ── TAB 2: Summary ───────────────
                      _SummaryTab(
                        total:     students.length,
                        paid:      paidN,
                        partial:   partN,
                        unpaid:    unpaidN,
                        collected: collN,
                        due:       dueN,
                        rows:      rows,
                        onPdf:     () => _pdf(rows),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
      ]),
    );
  }

  Widget _filterDrop<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.18),
            borderRadius: BorderRadius.circular(10)),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            dropdownColor: const Color(0xFF147A50),
            iconEnabledColor: Colors.white,
            style:
            const TextStyle(color: Colors.white, fontSize: 13),
            isExpanded: true,
            items: items,
            onChanged: onChanged,
          ),
        ),
      );
}

// ════════════════════════════════════════════════════════════
//  STUDENTS TAB
// ════════════════════════════════════════════════════════════
class _StudentTab extends StatelessWidget {
  final List<Map<String,dynamic>> rows;
  final int paidN, partN, unpaidN, collN;
  final void Function(Map<String,dynamic>) onPay;
  final Future<void> Function(Map<String,dynamic>) onUndo;

  const _StudentTab({
    required this.rows,
    required this.paidN, required this.partN,
    required this.unpaidN, required this.collN,
    required this.onPay, required this.onUndo,
  });

  @override
  Widget build(BuildContext context) {
    return Column(children: [

      // ── Quick stat strip ─────────────────────────────
      Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.symmetric(
            vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
            color: _cCard,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [BoxShadow(
                color: Colors.black.withOpacity(0.05),
                blurRadius: 8,
                offset: const Offset(0, 2))]),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _statItem('${rows.length}', 'Total',     _cBlue),
            _divider(),
            _statItem('$paidN',         'Paid',      _cGreen),
            _divider(),
            _statItem('$partN',         'Partial',   _cAmber),
            _divider(),
            _statItem('$unpaidN',       'Unpaid',    _cRed),
            _divider(),
            _statItem('₹$collN',        'Collected', _cGreen),
          ],
        ),
      ),

      // ── List ─────────────────────────────────────────
      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
          itemCount: rows.length,
          itemBuilder: (ctx, i) => _FeeCard(
            row:    rows[i],
            onPay:  () => onPay(rows[i]),
            onUndo: () => onUndo(rows[i]),
          ),
        ),
      ),
    ]);
  }

  Widget _statItem(String val, String label, Color color) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(val,
            style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: color)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(
                fontSize: 10, color: Colors.black45)),
      ]);

  Widget _divider() =>
      Container(height: 24, width: 1, color: Colors.grey.shade200);
}

// ════════════════════════════════════════════════════════════
//  FEE CARD
// ════════════════════════════════════════════════════════════
class _FeeCard extends StatefulWidget {
  final Map<String,dynamic>     row;
  final VoidCallback             onPay;
  final Future<void> Function()  onUndo;
  const _FeeCard(
      {required this.row,
        required this.onPay,
        required this.onUndo});
  @override
  State<_FeeCard> createState() => _FeeCardState();
}

class _FeeCardState extends State<_FeeCard> {
  bool _expanded = false;
  bool _busy     = false;

  @override
  Widget build(BuildContext context) {
    final r        = widget.row;
    final name     = r['name']         as String;
    final roll     = r['roll']         as String;
    final st       = r['status']       as String;
    final subs     = r['subjects']     as List<String>;
    final sf       = r['subjectFees']  as Map<String,int>;
    final ps       = r['paidSubjects'] as List<String>;
    final tot      = r['totalFee']     as int;
    final disc     = r['discount']     as int;   // ← NEW
    final finalFee = r['finalFee']     as int;   // ← NEW
    final paid     = r['paidAmount']   as int;
    final pend     = r['pendingFees']  as int;
    final done     = st == 'Paid';

    final Color sc = st == 'Paid'
        ? _cGreen
        : st == 'Partial'
        ? _cAmber
        : _cRed;

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: _cCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: sc.withOpacity(0.2)),
        boxShadow: [BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 6,
            offset: const Offset(0, 2))],
      ),
      child: Column(children: [

        // ── Main row ─────────────────────────────────────
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [

              // Avatar
              CircleAvatar(
                radius: 20,
                backgroundColor: sc.withOpacity(0.12),
                child: Text(
                  name.isNotEmpty ? name[0].toUpperCase() : '?',
                  style: TextStyle(
                      color: sc,
                      fontWeight: FontWeight.bold,
                      fontSize: 15),
                ),
              ),
              const SizedBox(width: 12),

              // Name + roll + pills
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 3),
                    Row(children: [
                      Text('Roll $roll',
                          style: TextStyle(
                              fontSize: 11,
                              color: Colors.grey.shade500)),
                      const SizedBox(width: 8),
                      // Show finalFee instead of raw totalFee
                      _pill('₹$finalFee', Colors.black54,
                          Colors.grey.shade100),
                      if (disc > 0) ...[
                        const SizedBox(width: 5),
                        _pill('-₹$disc', _cAmber,
                            _cAmber.withOpacity(0.1)),
                      ],
                      if (paid > 0) ...[
                        const SizedBox(width: 5),
                        _pill('₹$paid pd', _cGreen,
                            _cGreen.withOpacity(0.1)),
                      ],
                      if (pend > 0) ...[
                        const SizedBox(width: 5),
                        _pill('₹$pend due', _cRed,
                            _cRed.withOpacity(0.1)),
                      ],
                    ]),
                  ],
                ),
              ),
              const SizedBox(width: 8),

              // Status + buttons
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 9, vertical: 3),
                    decoration: BoxDecoration(
                        color: sc.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: sc.withOpacity(0.3))),
                    child: Text(st,
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.bold,
                            color: sc)),
                  ),
                  const SizedBox(height: 8),

                  if (_busy)
                    const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: _cGreen))
                  else
                    Row(children: [
                      GestureDetector(
                        onTap: () => setState(
                                () => _expanded = !_expanded),
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                              color: Colors.grey.shade100,
                              borderRadius:
                              BorderRadius.circular(8)),
                          child: Icon(
                              _expanded
                                  ? Icons.expand_less
                                  : Icons.expand_more,
                              size: 16,
                              color: Colors.black54),
                        ),
                      ),
                      const SizedBox(width: 6),
                      GestureDetector(
                        onTap: () async {
                          if (done) {
                            setState(() => _busy = true);
                            await widget.onUndo();
                            if (mounted) {
                              setState(() => _busy = false);
                            }
                          } else {
                            widget.onPay();
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: done
                                ? _cRed.withOpacity(0.1)
                                : _cGreen,
                            borderRadius:
                            BorderRadius.circular(8),
                            border: done
                                ? Border.all(
                                color: _cRed.withOpacity(0.3))
                                : null,
                          ),
                          child: Text(
                            done ? 'Undo' : 'Pay',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: done
                                    ? _cRed
                                    : Colors.white),
                          ),
                        ),
                      ),
                    ]),
                ],
              ),
            ],
          ),
        ),

        // ── Expanded subject breakdown ──────────────────
        if (_expanded) ...[
          Divider(height: 1, color: Colors.grey.shade100),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
            child: Column(
              children: [
                // Discount row if applicable
                if (disc > 0) ...[
                  Row(children: [
                    Icon(Icons.discount_outlined,
                        size: 15, color: _cAmber),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text('Discount applied',
                            style: TextStyle(
                                fontSize: 13,
                                color: _cAmber))),
                    Text('-₹$disc',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: _cAmber)),
                    const SizedBox(width: 8),
                    _pill('Off', _cAmber, _cAmber.withOpacity(0.1)),
                  ]),
                  const SizedBox(height: 8),
                  Row(children: [
                    Icon(Icons.receipt_outlined,
                        size: 15, color: _cBlue),
                    const SizedBox(width: 8),
                    Expanded(
                        child: Text('Final payable',
                            style: TextStyle(
                                fontSize: 13,
                                color: _cBlue))),
                    Text('₹$finalFee',
                        style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 13,
                            color: _cBlue)),
                    const SizedBox(width: 8),
                    _pill('Net', _cBlue, _cBlue.withOpacity(0.1)),
                  ]),
                  Divider(height: 16, color: Colors.grey.shade100),
                ],
                // Per-subject rows
                ...subs.map((s) {
                  final fee  = sf[s] ?? 0;
                  final isPd = ps.contains(s);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Icon(
                        isPd
                            ? Icons.check_circle_rounded
                            : Icons.radio_button_unchecked_rounded,
                        size: 15,
                        color: isPd
                            ? _cGreen
                            : Colors.grey.shade300,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                          child: Text(s,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: isPd
                                      ? Colors.black87
                                      : Colors.black45))),
                      Text('₹$fee',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: isPd
                                  ? _cGreen
                                  : Colors.black38)),
                      const SizedBox(width: 8),
                      _pill(
                          isPd ? 'Paid' : 'Due',
                          isPd ? _cGreen : _cRed,
                          isPd
                              ? _cGreen.withOpacity(0.1)
                              : _cRed.withOpacity(0.1)),
                    ]),
                  );
                }),
              ],
            ),
          ),
        ],
      ]),
    );
  }

  Widget _pill(String t, Color fg, Color bg) => Container(
    padding:
    const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
        color: bg, borderRadius: BorderRadius.circular(6)),
    child: Text(t,
        style: TextStyle(
            fontSize: 10,
            fontWeight: FontWeight.w600,
            color: fg)),
  );
}

// ════════════════════════════════════════════════════════════
//  SUMMARY TAB
// ════════════════════════════════════════════════════════════
class _SummaryTab extends StatelessWidget {
  final int total, paid, partial, unpaid, collected, due;
  final List<Map<String,dynamic>> rows;
  final VoidCallback onPdf;

  const _SummaryTab({
    required this.total, required this.paid, required this.partial,
    required this.unpaid, required this.collected, required this.due,
    required this.rows, required this.onPdf,
  });

  @override
  Widget build(BuildContext context) {
    final pct            = total == 0 ? 0.0 : paid / total;
    final totalDiscount  = rows.fold<int>(0, (a, r) => a + (r['discount']  as int));
    final totalFinalFee  = rows.fold<int>(0, (a, r) => a + (r['finalFee']  as int));

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [

          // ── 4 stat cards ──────────────────────────────
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 1.7,
            children: [
              _statCard('Total',   '$total',   Icons.people_outline,      _cBlue),
              _statCard('Paid',    '$paid',    Icons.check_circle_outline, _cGreen),
              _statCard('Partial', '$partial', Icons.pending_outlined,     _cAmber),
              _statCard('Unpaid',  '$unpaid',  Icons.cancel_outlined,      _cRed),
            ],
          ),
          const SizedBox(height: 10),

          // ── Fee breakdown row ─────────────────────────
          Row(children: [
            Expanded(child: _bigBox('Total Original', '₹${rows.fold<int>(0, (a, r) => a + (r["totalFee"] as int))}', Colors.blueGrey)),
            const SizedBox(width: 10),
            Expanded(child: _bigBox('Total Discount', '-₹$totalDiscount', _cAmber)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _bigBox('Final Fees',  '₹$totalFinalFee', _cBlue)),
            const SizedBox(width: 10),
            Expanded(child: _bigBox('Collected',   '₹$collected',     _cGreen)),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(child: _bigBox('Remaining Due', '₹$due', _cRed)),
            const SizedBox(width: 10),
            // Empty placeholder to keep layout balanced
            const Expanded(child: SizedBox()),
          ]),
          const SizedBox(height: 14),

          // ── Progress ──────────────────────────────────
          const Text('Collection Progress',
              style: TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(
              value: pct,
              minHeight: 10,
              backgroundColor: _cRed.withOpacity(0.12),
              valueColor: const AlwaysStoppedAnimation(_cGreen),
            ),
          ),
          const SizedBox(height: 4),
          Text('${(pct * 100).toStringAsFixed(1)}% fully paid',
              style: TextStyle(
                  fontSize: 11, color: Colors.grey.shade500)),

          // ── Pending list ──────────────────────────────
          if (partial + unpaid > 0) ...[
            const SizedBox(height: 18),
            const Text('Pending / Partial',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            ...rows
                .where((r) => r['status'] != 'Paid')
                .map((r) => _pendingTile(r)),
          ],

          const SizedBox(height: 20),

          // ── PDF button ────────────────────────────────
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton.icon(
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: const Text('Generate PDF Report',
                  style: TextStyle(
                      fontSize: 15, fontWeight: FontWeight.w600)),
              style: ElevatedButton.styleFrom(
                backgroundColor: _cGreen,
                foregroundColor: Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: onPdf,
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _statCard(
      String label, String value, IconData icon, Color color) =>
      Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
            color: color.withOpacity(0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: color.withOpacity(0.15))),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: color, size: 20),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value,
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: color)),
                Text(label,
                    style: const TextStyle(
                        fontSize: 11, color: Colors.black54)),
              ],
            ),
          ],
        ),
      );

  Widget _bigBox(String label, String value, Color color) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
            color: color, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style: const TextStyle(
                    color: Colors.white70, fontSize: 11)),
            const SizedBox(height: 3),
            Text(value,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold)),
          ],
        ),
      );

  Widget _pendingTile(Map<String,dynamic> r) {
    final isPartial = r['status'] == 'Partial';
    final color     = isPartial ? _cAmber : _cRed;
    final name      = r['name'] as String;
    final dueSubs   = (r['subjects'] as List<String>)
        .where((s) =>
    !(r['paidSubjects'] as List<String>).contains(s))
        .join(', ');

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding:
      const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
          color: _cCard,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withOpacity(0.25))),
      child: Row(children: [
        CircleAvatar(
          radius: 15,
          backgroundColor: color.withOpacity(0.12),
          child: Text(
              name.isNotEmpty ? name[0].toUpperCase() : '?',
              style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.bold,
                  fontSize: 12)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  style: const TextStyle(
                      fontWeight: FontWeight.w500, fontSize: 13)),
              if (dueSubs.isNotEmpty)
                Text('Due: $dueSubs',
                    style: TextStyle(fontSize: 11, color: color),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text('₹${r["pendingFees"]}',
                style: TextStyle(
                    color: color,
                    fontWeight: FontWeight.bold,
                    fontSize: 13)),
            Text(r['status'] as String,
                style: TextStyle(fontSize: 10, color: color)),
          ],
        ),
      ]),
    );
  }
}

// ── Inline helper ─────────────────────────────────────────
Widget _infoChip(String t, Color color) => Container(
  padding:
  const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
  decoration: BoxDecoration(
      color: color.withOpacity(0.1),
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: color.withOpacity(0.3))),
  child: Text(t,
      style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: color)),
);