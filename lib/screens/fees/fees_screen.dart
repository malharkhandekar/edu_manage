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

// ── Dashboard-aligned palette ─────────────────────────────
const _cAccent  = Color(0xFF6C63FF);
const _cGreen   = Color(0xFF059669);
const _cRed     = Color(0xFFDC2626);
const _cAmber   = Color(0xFFD97706);
const _cBlue    = Color(0xFF2563EB);
const _cWAGreen = Color(0xFF25D366);

// ════════════════════════════════════════════════════════════
// Course fees are one-time fees; month/year select payment history only.
int _feeInt(dynamic value) => value is num
    ? value.toInt()
    : int.tryParse(value?.toString() ?? '') ?? 0;

int _nonNegative(int value) => value < 0 ? 0 : value;

Map<String, int> _subjectFeeMap(Map<String, dynamic> student) {
  final raw = student['subjectFees'];
  if (raw is! Map) return <String, int>{};
  return raw.map<String, int>((key, value) =>
      MapEntry(key.toString(), _nonNegative(_feeInt(value))));
}

List<String> _subjectList(Map<String, dynamic> student) =>
    (student['subjects'] as List? ?? const [])
        .map((value) => value.toString()).toList();

int _netCourseFee(Map<String, dynamic> student) {
  final gross = _subjectFeeMap(student).values.fold<int>(0, (a, b) => a + b);
  return _nonNegative(student['fees'] == null
      ? gross - _nonNegative(_feeInt(student['discount']))
      : _feeInt(student['fees']));
}

int _recordPaid(Map<String, dynamic> record) =>
    _nonNegative(_feeInt(record['paidAmount']));

bool _recordInMonth(Map<String, dynamic> record, int month, int year) =>
    _feeInt(record['month']) == month && _feeInt(record['year']) == year;

String _courseStatus(int total, int paid) =>
    paid >= total ? 'Paid' : paid > 0 ? 'Partial' : 'Unpaid';

// Legacy records contain only a paid-subject list. Reconstruct a conservative
// allocation, never assigning more money than the recorded installment.
Map<String, int> _recordSubjectPayments(
    Map<String, dynamic> record, Map<String, int> subjectFees) {
  final result = <String, int>{};
  var left = _recordPaid(record);
  final raw = record['subjectPayments'];
  if (raw is Map) {
    for (final entry in raw.entries) {
      final subject = entry.key.toString();
      if (!subjectFees.containsKey(subject)) continue;
      final amount = _nonNegative(_feeInt(entry.value));
      final allocated = amount < left ? amount : left;
      result[subject] = allocated;
      left -= allocated;
    }
  } else {
    for (final subject in (record['paidSubjects'] as List? ?? const [])
        .map((value) => value.toString()).toSet()) {
      final fee = subjectFees[subject] ?? 0;
      final allocated = fee < left ? fee : left;
      result[subject] = allocated;
      left -= allocated;
    }
  }
  return result;
}

Map<String, int> _allSubjectPayments(
    Iterable<Map<String, dynamic>> records, Map<String, int> subjectFees) {
  final result = <String, int>{};
  for (final record in records) {
    for (final entry in _recordSubjectPayments(record, subjectFees).entries) {
      result.update(entry.key, (old) => old + entry.value,
          ifAbsent: () => entry.value);
    }
  }
  return result;
}

class _FeeLedgerChanged implements Exception {}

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
  final Set<String> _activePayments = <String>{};

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() { _tabs.dispose(); super.dispose(); }

  // ── Theme helpers ─────────────────────────────────────────
  bool get _isDark =>
      Theme.of(context).brightness == Brightness.dark;

  Color get _bgColor =>
      _isDark ? const Color(0xFF0F0F1A) : const Color(0xFFF7F7FB);

  Color get _cardColor =>
      _isDark ? const Color(0xFF1C1C2E) : Colors.white;

  Color get _borderColor => _isDark
      ? Colors.white.withOpacity(0.07)
      : _cAccent.withOpacity(0.10);

  Color get _textPrimary =>
      _isDark ? Colors.white : const Color(0xFF1A1A2E);

  Color get _textSecondary =>
      _isDark ? Colors.white60 : const Color(0xFF6B7280);

  Color get _textTertiary =>
      _isDark ? Colors.white30 : const Color(0xFF9CA3AF);

  // ── Firestore helpers ─────────────────────────────────────
  // Both the payment ledger and the student's pending balance are changed in
  // one transaction. A revision on the student detects concurrent additions
  // to the ledger, including installments paid in another month.
  Future<void> _mutateFees({
    required String sid,
    required int month,
    required int year,
    int? amount,
    List<String> chosenSubjects = const [],
    String? paymentId,
    int? expectedUndoAmount,
  }) async {
    final uid = UserService.uid;
    final students = UserService.userCollection('students')
    as CollectionReference<Map<String, dynamic>>;
    final fees = UserService.userCollection('fees')
    as CollectionReference<Map<String, dynamic>>;
    final studentRef = students.doc(sid);
    // Existing auto-ID documents remain intact; the canonical document is
    // used for new payments, so updated devices converge on one document.
    final monthRef = fees.doc('${sid}_${year}_${month.toString().padLeft(2, '0')}');

    for (var attempt = 0; attempt < 5; attempt++) {
      final before = await studentRef.get(const GetOptions(source: Source.server));
      if (!before.exists) throw Exception('Student no longer exists.');
      final revision = _feeInt(before.data()?['feeRevision']);
      final ledger = await fees.where('studentId', isEqualTo: sid)
          .get(const GetOptions(source: Source.server));
      final refs = <String, DocumentReference<Map<String, dynamic>>>{
        for (final item in ledger.docs) item.id: item.reference,
        monthRef.id: monthRef,
      };

      try {
        await FirebaseFirestore.instance.runTransaction<void>((transaction) async {
          final studentSnap = await transaction.get(studentRef);
          if (!studentSnap.exists) throw Exception('Student no longer exists.');
          final student = studentSnap.data()!;
          if (_feeInt(student['feeRevision']) != revision) {
            throw _FeeLedgerChanged();
          }

          // Read every known ledger document before writing anything.
          final records = <String, Map<String, dynamic>>{};
          for (final entry in refs.entries) {
            final doc = await transaction.get(entry.value);
            if (doc.exists) {
              final data = doc.data()!;
              if (data['studentId'] != sid) {
                throw Exception('Payment record belongs to a different student.');
              }
              records[entry.key] = data;
            }
          }
          final courseFee = _netCourseFee(student);
          final coursePaid = records.values.fold<int>(
              0, (total, record) => total + _recordPaid(record));
          final selected = records.entries
              .where((entry) => _recordInMonth(entry.value, month, year))
              .toList();

          if (amount == null) {
            final undoAmount = selected.fold<int>(
                0, (total, entry) => total + _recordPaid(entry.value));
            if (undoAmount != expectedUndoAmount) {
              throw Exception('Payments changed. Refresh and confirm Undo again.');
            }
            if (undoAmount == 0) return;
            // Undo the selected month's installments, never other months.
            for (final entry in selected) {
              transaction.delete(refs[entry.key]!);
            }
            transaction.update(studentRef, {
              'pendingFees': _nonNegative(courseFee - (coursePaid - undoAmount)),
              'feeRevision': revision + 1,
            });
            return;
          }

          final priorMonth = records[monthRef.id] ?? <String, dynamic>{};
          final paymentIds = List<String>.from(priorMonth['paymentIds'] ?? const []);
          // A retry of the same confirmation cannot add money twice.
          final paymentAmounts = Map<String, dynamic>.from(
              priorMonth['paymentAmounts'] as Map? ?? const {});
          if (paymentId != null && paymentIds.contains(paymentId)) {
            if (_feeInt(paymentAmounts[paymentId]) != amount) {
              throw Exception('Your previous payment was already saved. Reopen the form.');
            }
            return;
          }

          final pending = _nonNegative(courseFee - coursePaid);
          if (amount <= 0 || amount > pending) {
            throw Exception('Payment must be between ₹1 and ₹$pending. Refresh the balance.');
          }
          final subjectFees = _subjectFeeMap(student);
          final validSubjects = _subjectList(student).toSet();
          if (chosenSubjects.any((subject) => !validSubjects.contains(subject))) {
            throw Exception('Student subjects changed. Reopen the payment form.');
          }
          final accumulated = _allSubjectPayments(records.values, subjectFees);
          final monthAllocations = _recordSubjectPayments(priorMonth, subjectFees);
          var left = amount;
          // Allocate an installment only up to each selected subject's
          // outstanding gross fee. A general installment stays unallocated.
          for (final subject in chosenSubjects.toSet()) {
            final due = _nonNegative((subjectFees[subject] ?? 0) -
                (accumulated[subject] ?? 0));
            final allocated = due < left ? due : left;
            if (allocated > 0) {
              monthAllocations.update(subject, (old) => old + allocated,
                  ifAbsent: () => allocated);
            }
            left -= allocated;
          }
          final newCoursePaid = coursePaid + amount;
          final status = _courseStatus(courseFee, newCoursePaid);
          if (paymentId != null) {
            paymentIds.add(paymentId);
            paymentAmounts[paymentId] = amount;
          }
          transaction.set(monthRef, {
            'studentId': sid,
            'month': month,
            'year': year,
            'paidSubjects': monthAllocations.entries
                .where((entry) => entry.value >= (subjectFees[entry.key] ?? 0))
                .map((entry) => entry.key).toList(),
            'subjectPayments': monthAllocations,
            'paidAmount': _recordPaid(priorMonth) + amount,
            'paymentIds': paymentIds,
            'paymentAmounts': paymentAmounts,
            'userId': uid,
            'status': status,
            'date': FieldValue.serverTimestamp(),
          }, SetOptions(merge: true));
          transaction.update(studentRef, {
            'pendingFees': _nonNegative(courseFee - newCoursePaid),
            'feeRevision': revision + 1,
          });
        });
        return;
      } on _FeeLedgerChanged {
        // Refresh the query if another updated device created a new record.
        if (attempt == 4) {
          throw Exception('Payments are changing. Please try again.');
        }
      }
    }
  }

  void _feeMessage(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? _cRed : _cGreen,
    ));
  }

  Future<void> _undo({
    required String sid,
    required int month,
    required int year,
    required int monthPaid,
  }) async {
    if (monthPaid <= 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Undo payment?'),
        content: Text('Remove ₹$monthPaid paid in ${_kMonths[month - 1]} $year? '
            'Payments from other months will remain unchanged.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Undo')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _mutateFees(sid: sid, month: month, year: year,
          expectedUndoAmount: monthPaid);
      _feeMessage('Payment undone and balance updated.');
    } catch (e) {
      _feeMessage('Undo failed: $e', error: true);
    }
  }

  // ── Pay Bottom Sheet ──────────────────────────────────────
  Future<void> _showPaySheet(BuildContext ctx, Map<String,dynamic> r) async {
    final isDark       = Theme.of(ctx).brightness == Brightness.dark;
    final sheetBg      = isDark ? const Color(0xFF1C1C2E) : Colors.white;
    final inputBg      = isDark
        ? _cGreen.withOpacity(0.08)
        : _cGreen.withOpacity(0.05);
    final sid          = r['id']           as String;
    if (_activePayments.contains(sid)) {
      _feeMessage('A payment for this student is already processing.', error: true);
      return;
    }
    final name         = r['name']         as String;
    final subjects     = r['subjects']     as List<String>;
    final alreadyPaid  = r['paidSubjects'] as List<String>;
    final pending      = r['pendingFees']  as int;
    final totalFee     = r['finalFee']     as int;
    final subjectDue   = r['subjectDue'] as Map<String, int>;
    final month        = r['month'] as int;
    final year         = r['year'] as int;
    final paymentId    = UserService.userCollection('fees').doc().id;
    final unpaid       = subjects
        .where((s) => !alreadyPaid.contains(s)).toList();

    final chosen  = <String>[];
    bool  saving  = false;
    final amtCtrl = TextEditingController(
        text: pending > 0 ? '$pending' : '');

    await showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => StatefulBuilder(builder: (bCtx, bSet) {
        final entered   = int.tryParse(amtCtrl.text) ?? 0;
        final remaining = _nonNegative(pending - entered);
        final validAmount = entered > 0 && entered <= pending;

        return Padding(
          padding: EdgeInsets.only(
              bottom: MediaQuery.of(bCtx).viewInsets.bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(bCtx).size.height * 0.90,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: sheetBg,
                borderRadius: const BorderRadius.vertical(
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

                          // Handle
                          Center(
                            child: Container(
                              width: 36, height: 4,
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white12
                                    : Colors.grey.shade200,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                          const SizedBox(height: 18),

                          // Header
                          Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withOpacity(0.04)
                                  : const Color(0xFFF7F7FB),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: _cAccent.withOpacity(0.12),
                                  width: 0.5),
                            ),
                            child: Row(children: [
                              Container(
                                width: 42, height: 42,
                                decoration: BoxDecoration(
                                  color: _cAccent.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Center(
                                  child: Text(
                                    name.isNotEmpty
                                        ? name[0].toUpperCase() : '?',
                                    style: const TextStyle(
                                        color: _cAccent,
                                        fontWeight: FontWeight.w700,
                                        fontSize: 17),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(child: Column(
                                crossAxisAlignment:
                                CrossAxisAlignment.start,
                                children: [
                                  Text(name,
                                      style: TextStyle(
                                          color: isDark
                                              ? Colors.white
                                              : const Color(0xFF1A1A2E),
                                          fontWeight: FontWeight.w700,
                                          fontSize: 15,
                                          letterSpacing: -0.2)),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${_kMonths[month - 1]} $year  ·  Course ₹$totalFee',
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: isDark
                                            ? Colors.white38
                                            : const Color(0xFF9CA3AF)),
                                  ),
                                ],
                              )),
                            ]),
                          ),
                          const SizedBox(height: 20),

                          // Already paid chips
                          if (alreadyPaid.isNotEmpty) ...[
                            _sheetLabel('Already Paid', isDark),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6, runSpacing: 6,
                              children: alreadyPaid.map((s) =>
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 10, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: _cGreen.withOpacity(0.10),
                                      borderRadius:
                                      BorderRadius.circular(20),
                                      border: Border.all(
                                          color: _cGreen.withOpacity(0.3)),
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                            Icons.check_circle_rounded,
                                            size: 11,
                                            color: _cGreen),
                                        const SizedBox(width: 5),
                                        Text(s, style: const TextStyle(
                                            fontSize: 12,
                                            color: _cGreen,
                                            fontWeight: FontWeight.w600)),
                                      ],
                                    ),
                                  )).toList(),
                            ),
                            const SizedBox(height: 16),
                          ],

                          // Subject checkboxes
                          if (unpaid.isNotEmpty) ...[
                            _sheetLabel('Select Subjects to Pay', isDark),
                            const SizedBox(height: 8),
                            ...unpaid.map((s) {
                              final fee = subjectDue[s] ?? 0;
                              final sel = chosen.contains(s);
                              return GestureDetector(
                                onTap: saving ? null : () => bSet(() {
                                  sel
                                      ? chosen.remove(s)
                                      : chosen.add(s);
                                  final auto = chosen.fold(
                                      0, (a, x) => a + (subjectDue[x] ?? 0));
                                  final suggested = auto > pending ? pending : auto;
                                  amtCtrl.text = chosen.isEmpty
                                      ? '$pending' : '$suggested';
                                }),
                                child: Container(
                                  margin: const EdgeInsets.only(bottom: 8),
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 14, vertical: 12),
                                  decoration: BoxDecoration(
                                    color: sel
                                        ? _cAccent.withOpacity(0.07)
                                        : (isDark
                                        ? Colors.white.withOpacity(0.04)
                                        : const Color(0xFFF7F7FB)),
                                    borderRadius:
                                    BorderRadius.circular(12),
                                    border: Border.all(
                                      color: sel
                                          ? _cAccent.withOpacity(0.4)
                                          : (isDark
                                          ? Colors.white.withOpacity(0.07)
                                          : _cAccent.withOpacity(0.10)),
                                      width: 0.5,
                                    ),
                                  ),
                                  child: Row(children: [
                                    Icon(
                                      sel
                                          ? Icons.check_box_rounded
                                          : Icons.check_box_outline_blank_rounded,
                                      color: sel
                                          ? _cAccent
                                          : (isDark
                                          ? Colors.white30
                                          : const Color(0xFF9CA3AF)),
                                      size: 20,
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Text(s,
                                          style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: FontWeight.w500,
                                              color: sel
                                                  ? (isDark
                                                  ? Colors.white
                                                  : const Color(0xFF1A1A2E))
                                                  : (isDark
                                                  ? Colors.white60
                                                  : const Color(0xFF6B7280)))),
                                    ),
                                    Text('₹$fee',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 14,
                                            color: sel
                                                ? _cAccent
                                                : (isDark
                                                ? Colors.white38
                                                : const Color(0xFF9CA3AF)))),
                                  ]),
                                ),
                              );
                            }),
                            const SizedBox(height: 14),
                          ],

                          // Amount input
                          _sheetLabel('Amount Received', isDark),
                          const SizedBox(height: 8),
                          Container(
                            decoration: BoxDecoration(
                              color: inputBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                  color: _cGreen.withOpacity(0.3),
                                  width: 1.5),
                            ),
                            child: TextField(
                              controller: amtCtrl,
                              enabled: !saving,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                              ],
                              onChanged: (_) => bSet(() {}),
                              style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w700,
                                  color: _cGreen),
                              decoration: InputDecoration(
                                prefixText: '₹  ',
                                prefixStyle: const TextStyle(
                                    fontSize: 26,
                                    fontWeight: FontWeight.w700,
                                    color: _cGreen),
                                hintText: '0',
                                hintStyle: TextStyle(
                                    color: isDark
                                        ? Colors.white12
                                        : Colors.black26),
                                border: InputBorder.none,
                                contentPadding:
                                const EdgeInsets.symmetric(
                                    horizontal: 16, vertical: 14),
                              ),
                            ),
                          ),

                          if (entered > 0) ...[
                            const SizedBox(height: 10),
                            Row(
                              mainAxisAlignment:
                              MainAxisAlignment.spaceBetween,
                              children: [
                                _infoChip(
                                    'Paying ₹$entered', _cGreen, isDark),
                                _infoChip(
                                    entered > pending
                                        ? 'Exceeds balance'
                                        : remaining == 0
                                        ? 'Fully Cleared ✓'
                                        : 'Remaining ₹$remaining',
                                    entered > pending ? _cRed : remaining == 0 ? _cGreen : _cAmber,
                                    isDark),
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
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                    child: SizedBox(
                      width: double.infinity,
                      height: 52,
                      child: ElevatedButton(
                        onPressed: (!validAmount || saving)
                            ? null
                            : () async {
                          if (saving || !_activePayments.add(sid)) return;
                          bSet(() => saving = true);
                          try {
                            await _mutateFees(
                              sid: sid,
                              month: month,
                              year: year,
                              chosenSubjects: List.of(chosen),
                              amount: entered,
                              paymentId: paymentId,
                            );
                            if (bCtx.mounted) Navigator.pop(bCtx);
                            _feeMessage('Payment saved and balance updated.');
                          } catch (e) {
                            _feeMessage('Payment failed: $e', error: true);
                            if (bCtx.mounted) bSet(() => saving = false);
                          } finally {
                            _activePayments.remove(sid);
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: validAmount
                              ? _cAccent
                              : (isDark
                              ? Colors.white12
                              : Colors.grey.shade200),
                          foregroundColor: Colors.white,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        child: saving
                            ? const SizedBox(
                            width: 20, height: 20,
                            child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 2))
                            : const Text('Confirm Payment',
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2)),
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

  // ── Build PDF document (shared between print & share) ─────
  Future<pw.Document> _buildPdfDocument(
      List<Map<String,dynamic>> rows) async {
    final doc    = pw.Document();
    final mlabel = _kMonths[_month - 1];
    final paid   = rows.where((r) => r['status'] == 'Paid').length;
    final part   = rows.where((r) => r['status'] == 'Partial').length;
    final unp    = rows.where((r) => r['status'] == 'Unpaid').length;

    final totalOriginal  = rows.fold<int>(0, (a, r) => a + (r['totalFee']   as int));
    final totalDiscount  = rows.fold<int>(0, (a, r) => a + (r['discount']   as int));
    final totalFinal     = rows.fold<int>(0, (a, r) => a + (r['finalFee']   as int));
    final totalCollected = rows.fold<int>(0, (a, r) => a + (r['monthPaidAmount'] as int));
    final totalRemaining = rows.fold<int>(0, (a, r) => a + (r['remaining']  as int));

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(28),
      build: (_) => [
        pw.Container(
          padding: const pw.EdgeInsets.all(14),
          decoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#6C63FF'),
              borderRadius: pw.BorderRadius.circular(8)),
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
                  pw.Text('$_cls  •  $mlabel $_year | Course balance',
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

        pw.Row(children: [
          _pBox('Total',     '${rows.length}',     PdfColor.fromHex('#2563EB')),
          pw.SizedBox(width: 6),
          _pBox('Paid',      '$paid',              PdfColor.fromHex('#059669')),
          pw.SizedBox(width: 6),
          _pBox('Partial',   '$part',              PdfColor.fromHex('#D97706')),
          pw.SizedBox(width: 6),
          _pBox('Unpaid',    '$unp',               PdfColor.fromHex('#DC2626')),
          pw.SizedBox(width: 6),
          _pBox('Month Paid', 'Rs.$totalCollected', PdfColor.fromHex('#6C63FF')),
          pw.SizedBox(width: 6),
          _pBox('Remaining', 'Rs.$totalRemaining', PdfColor.fromHex('#DC2626')),
        ]),
        pw.SizedBox(height: 16),

        pw.TableHelper.fromTextArray(
          headers: [
            '#', 'Name', 'Roll', 'Orig. Fee', 'Discount',
            'Final Fee', 'Course Paid', 'Remaining', 'Status',
          ],
          data: rows.asMap().entries.map((e) {
            final r = e.value;
            return [
              '${e.key + 1}',
              r['name'],
              r['roll'].toString(),
              'Rs.${r["totalFee"]}',
              (r['discount'] as int) > 0 ? '-Rs.${r["discount"]}' : '-',
              'Rs.${r["finalFee"]}',
              'Rs.${r["paidAmount"]}',
              'Rs.${r["remaining"]}',
              r['status'],
            ];
          }).toList(),
          headerStyle: pw.TextStyle(
              fontWeight: pw.FontWeight.bold, fontSize: 8),
          cellStyle: const pw.TextStyle(fontSize: 8),
          cellAlignments: {
            0: pw.Alignment.center,
            2: pw.Alignment.center,
            8: pw.Alignment.center,
          },
          border: pw.TableBorder.all(
              color: PdfColors.grey300, width: 0.5),
          headerDecoration: pw.BoxDecoration(
              color: PdfColor.fromHex('#EEEDFE')),
        ),
        pw.SizedBox(height: 12),

        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: PdfColor.fromHex('#F5F4FF'),
            border: pw.Border.all(
                color: PdfColor.fromHex('#6C63FF'), width: 1),
            borderRadius: pw.BorderRadius.circular(6),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                '$_cls  —  $mlabel $_year  |  Class Summary',
                style: pw.TextStyle(
                    fontSize: 10,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColor.fromHex('#6C63FF')),
              ),
              pw.SizedBox(height: 10),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  _footerCell('Original Fees',  'Rs.$totalOriginal'),
                  _footerCell('Total Discount', 'Rs.$totalDiscount',
                      color: PdfColor.fromHex('#D97706')),
                  _footerCell('Final Fees',     'Rs.$totalFinal'),
                  _footerCell('Month Paid',      'Rs.$totalCollected',
                      color: PdfColor.fromHex('#059669')),
                  _footerCell('Remaining',      'Rs.$totalRemaining',
                      color: PdfColor.fromHex('#DC2626')),
                ],
              ),
            ],
          ),
        ),
      ],
    ));

    return doc;
  }

  // ── Print PDF ─────────────────────────────────────────────
  Future<void> _pdf(List<Map<String,dynamic>> rows) async {
    final doc    = await _buildPdfDocument(rows);
    final mlabel = _kMonths[_month - 1];
    await Printing.layoutPdf(
      onLayout: (_) async => doc.save(),
      name: 'Fees_${_cls}_${mlabel}_$_year.pdf',
    );
  }

  // ── Share PDF via WhatsApp ────────────────────────────────
  Future<void> _sharePdfViaWhatsApp(
      List<Map<String,dynamic>> rows) async {
    try {
      final doc     = await _buildPdfDocument(rows);
      final bytes   = await doc.save();
      final mlabel  = _kMonths[_month - 1];
      final tempDir = await getTemporaryDirectory();
      final fileName =
      'Fees_${_cls}_${mlabel}_$_year.pdf'
          .replaceAll(' ', '_');
      final file = File('${tempDir.path}/$fileName');
      await file.writeAsBytes(bytes);

      final result = await Share.shareXFiles(
        [XFile(file.path, mimeType: 'application/pdf')],
        text: 'Fee Report — $_cls  •  $mlabel $_year',
        subject: 'Fee Report',
      );

      if (mounted && result.status == ShareResultStatus.dismissed) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Share cancelled')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              backgroundColor: _cRed,
              content: Text('Share error: $e')),
        );
      }
    }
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

  pw.Widget _footerCell(String label, String value,
      {PdfColor? color}) =>
      pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(label,
              style: const pw.TextStyle(
                  fontSize: 8, color: PdfColors.grey600)),
          pw.SizedBox(height: 3),
          pw.Text(value,
              style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: pw.FontWeight.bold,
                  color: color ?? PdfColors.black)),
        ],
      );

  // ════════════════════════════════════════════════════════
  //  BUILD
  // ════════════════════════════════════════════════════════
  @override
  Widget build(BuildContext context) {
    final isDark   = _isDark;
    final bg       = _bgColor;
    final card     = _cardColor;
    final border   = _borderColor;
    final textPri  = _textPrimary;
    final textTert = _textTertiary;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        foregroundColor: textPri,
        elevation: 0,
        systemOverlayStyle: isDark
            ? SystemUiOverlayStyle.light
            : SystemUiOverlayStyle.dark,
        titleSpacing: 20,
        title: Row(children: [
          Container(
            width: 32, height: 32,
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              borderRadius: BorderRadius.circular(9),
            ),
            child: const Icon(
                Icons.account_balance_wallet_rounded,
                color: _cRed, size: 16),
          ),
          const SizedBox(width: 10),
          Text('Fee Management',
              style: TextStyle(
                  color: textPri,
                  fontWeight: FontWeight.w700,
                  fontSize: 17,
                  letterSpacing: -0.3)),
        ]),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(96),
          child: Column(children: [
            // ── Filter bar ────────────────────────────
            Container(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(children: [
                Expanded(child: _filterDrop<String>(
                  value: _cls,
                  label: 'Class',
                  icon: Icons.school_rounded,
                  items: _kClasses
                      .map((c) => DropdownMenuItem(
                      value: c, child: Text(c)))
                      .toList(),
                  onChanged: (v) => setState(() => _cls = v!),
                  card: card, border: border,
                  textPri: textPri, textTert: textTert,
                )),
                const SizedBox(width: 8),
                Expanded(child: _filterDrop<int>(
                  value: _month,
                  label: 'Month',
                  icon: Icons.calendar_month_rounded,
                  items: List.generate(12, (i) =>
                      DropdownMenuItem(
                          value: i + 1,
                          child: Text(_kMonths[i].substring(0, 3)))),
                  onChanged: (v) => setState(() => _month = v!),
                  card: card, border: border,
                  textPri: textPri, textTert: textTert,
                )),
                const SizedBox(width: 8),
                Expanded(child: _filterDrop<int>(
                  value: _year,
                  label: 'Year',
                  icon: Icons.date_range_rounded,
                  items: [2023, 2024, 2025, 2026, 2027]
                      .map((y) => DropdownMenuItem(
                      value: y, child: Text('$y')))
                      .toList(),
                  onChanged: (v) => setState(() => _year = v!),
                  card: card, border: border,
                  textPri: textPri, textTert: textTert,
                )),
              ]),
            ),

            // ── Tab bar ───────────────────────────────
            Container(
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: card,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: border, width: 0.5),
              ),
              child: TabBar(
                controller: _tabs,
                indicator: BoxDecoration(
                  color: _cAccent,
                  borderRadius: BorderRadius.circular(9),
                ),
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                labelColor: Colors.white,
                unselectedLabelColor: textTert,
                labelStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    letterSpacing: -0.2),
                tabs: const [
                  Tab(
                    height: 36,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.people_alt_rounded, size: 15),
                        SizedBox(width: 6),
                        Text('Students'),
                      ],
                    ),
                  ),
                  Tab(
                    height: 36,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.bar_chart_rounded, size: 15),
                        SizedBox(width: 6),
                        Text('Summary'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ]),
        ),
      ),

      body: StreamBuilder<QuerySnapshot>(
        stream: UserService.userCollection('students')
            .where('class', isEqualTo: _cls)
            .snapshots(),
        builder: (ctx, ss) {
          if (ss.hasError) {
            return Center(child: Text('Unable to load students: ${ss.error}'));
          }
          if (!ss.hasData) {
            return const Center(child: CircularProgressIndicator(
                color: _cAccent));
          }

          final students = List.of(ss.data!.docs)
            ..sort((a, b) =>
                (a['name']?.toString() ?? '')
                    .toLowerCase()
                    .compareTo(
                    (b['name']?.toString() ?? '').toLowerCase()));

          if (students.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: _cAccent.withOpacity(0.08),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(
                        Icons.people_alt_rounded,
                        color: _cAccent, size: 48),
                  ),
                  const SizedBox(height: 16),
                  Text('No students in $_cls',
                      style: TextStyle(
                          color: textPri,
                          fontSize: 16,
                          fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text('Add students to track fees',
                      style: TextStyle(
                          color: textTert, fontSize: 13)),
                ],
              ),
            );
          }

          return StreamBuilder<QuerySnapshot>(
            stream: UserService.userCollection('fees').snapshots(),
            builder: (ctx, fs) {
              if (fs.hasError) {
                return Center(child: Text('Unable to load fees: ${fs.error}'));
              }
              if (!fs.hasData) {
                return const Center(child: CircularProgressIndicator(
                    color: _cAccent));
              }

              final feeMap = <String, List<Map<String, dynamic>>>{};
              for (final doc in fs.data!.docs) {
                final record = Map<String, dynamic>.from(doc.data() as Map);
                final sid = record['studentId']?.toString();
                if (sid == null || sid.isEmpty) continue;
                feeMap.putIfAbsent(sid, () => []).add(record);
              }

              final rows = students.map((s) {
                final sd = Map<String, dynamic>.from(s.data() as Map);
                final sub = _subjectList(sd);
                final sf = _subjectFeeMap(sd);
                final tot = sf.values.fold<int>(0, (a, b) => a + b);
                final discount = _nonNegative(_feeInt(sd['discount']));
                final finalFee = _netCourseFee(sd);
                final records = feeMap[s.id] ?? const <Map<String, dynamic>>[];
                final paid = records.fold<int>(0, (a, r) => a + _recordPaid(r));
                final monthPaid = records
                    .where((r) => _recordInMonth(r, _month, _year))
                    .fold<int>(0, (a, r) => a + _recordPaid(r));
                final pend = _nonNegative(finalFee - paid);
                final st = _courseStatus(finalFee, paid);
                final allocated = _allSubjectPayments(records, sf);
                final subjectDue = <String, int>{
                  for (final subject in sub)
                    subject: pend == 0 ? 0 : _nonNegative(
                        (sf[subject] ?? 0) - (allocated[subject] ?? 0)),
                };
                final ps = sub.where((subject) => subjectDue[subject] == 0).toList();
                return {
                  'id':           s.id,
                  'name':         sd['name']?.toString() ?? '',
                  'roll':         sd['roll']?.toString() ?? '-',
                  'subjects':     sub,
                  'subjectFees':  sf,
                  'totalFee':     tot,
                  'discount':     discount,
                  'finalFee':     finalFee,
                  'paidSubjects': ps,
                  'paidAmount':   paid,
                  'monthPaidAmount': monthPaid,
                  'month': _month,
                  'year': _year,
                  'subjectDue': subjectDue,
                  'status':       st,
                  'pendingFees':  pend,
                  'remaining':    pend,
                };
              }).toList();

              final paidN   = rows.where((r) => r['status'] == 'Paid').length;
              final partN   = rows.where((r) => r['status'] == 'Partial').length;
              final unpaidN = rows.where((r) => r['status'] == 'Unpaid').length;
              final collN   = rows.fold<int>(0, (a, r) => a + (r['monthPaidAmount'] as int));
              final dueN    = rows.fold<int>(0, (a, r) => a + (r['pendingFees'] as int));

              return TabBarView(
                controller: _tabs,
                children: [
                  _StudentTab(
                    rows:    rows,
                    paidN:   paidN,
                    partN:   partN,
                    unpaidN: unpaidN,
                    collN:   collN,
                    card:    card,
                    border:  border,
                    textPri: textPri,
                    textSec: _textSecondary,
                    textTert:textTert,
                    isDark:  isDark,
                    onPay:   (r) => _showPaySheet(ctx, r),
                    onUndo:  (r) => _undo(
                      sid:         r['id']          as String,
                      month:       r['month'] as int,
                      year:        r['year'] as int,
                      monthPaid:   r['monthPaidAmount'] as int,
                    ),
                  ),
                  _SummaryTab(
                    total:     students.length,
                    paid:      paidN,
                    partial:   partN,
                    unpaid:    unpaidN,
                    collected: collN,
                    due:       dueN,
                    rows:      rows,
                    card:      card,
                    border:    border,
                    textPri:   textPri,
                    textSec:   _textSecondary,
                    textTert:  textTert,
                    isDark:    isDark,
                    onPdf:     () => _pdf(rows),
                    onShare:   () => _sharePdfViaWhatsApp(rows), // ← NEW
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }

  // ── Filter dropdown ───────────────────────────────────────
  Widget _filterDrop<T>({
    required T value,
    required String label,
    required IconData icon,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?> onChanged,
    required Color card,
    required Color border,
    required Color textPri,
    required Color textTert,
  }) =>
      Container(
        padding: const EdgeInsets.symmetric(
            horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
          color: card,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: border, width: 0.5),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<T>(
            value: value,
            dropdownColor: card,
            iconEnabledColor: _cAccent,
            icon: const Icon(
                Icons.keyboard_arrow_down_rounded, size: 18),
            style: TextStyle(
                color: textPri,
                fontSize: 12,
                fontWeight: FontWeight.w600),
            isExpanded: true,
            items: items,
            onChanged: onChanged,
          ),
        ),
      );

  // ── Sheet helpers ─────────────────────────────────────────
  Widget _sheetLabel(String t, bool isDark) => Text(t,
      style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
          color: isDark ? Colors.white38 : const Color(0xFF9CA3AF)));
}

// ════════════════════════════════════════════════════════════
//  STUDENTS TAB
// ════════════════════════════════════════════════════════════
class _StudentTab extends StatelessWidget {
  final List<Map<String,dynamic>> rows;
  final int paidN, partN, unpaidN, collN;
  final Color card, border, textPri, textSec, textTert;
  final bool isDark;
  final void Function(Map<String,dynamic>) onPay;
  final Future<void> Function(Map<String,dynamic>) onUndo;

  const _StudentTab({
    required this.rows,
    required this.paidN,  required this.partN,
    required this.unpaidN, required this.collN,
    required this.card,   required this.border,
    required this.textPri, required this.textSec,
    required this.textTert, required this.isDark,
    required this.onPay,  required this.onUndo,
  });

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      // ── Stat strip ────────────────────────────────────
      Container(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        padding: const EdgeInsets.symmetric(
            vertical: 14, horizontal: 10),
        decoration: BoxDecoration(
            color: card,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border, width: 0.5)),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _statChip('${rows.length}', 'Total',     _cBlue),
            _vDivider(),
            _statChip('$paidN',         'Paid',      _cGreen),
            _vDivider(),
            _statChip('$partN',         'Partial',   _cAmber),
            _vDivider(),
            _statChip('$unpaidN',       'Unpaid',    _cRed),
            _vDivider(),
            _statChip('₹$collN',        'Month Paid', _cAccent),
          ],
        ),
      ),

      Expanded(
        child: ListView.builder(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          itemCount: rows.length,
          itemBuilder: (ctx, i) => _FeeCard(
            key: ValueKey(rows[i]['id']),
            row:      rows[i],
            card:     card,
            border:   border,
            textPri:  textPri,
            textSec:  textSec,
            textTert: textTert,
            isDark:   isDark,
            onPay:    () => onPay(rows[i]),
            onUndo:   () => onUndo(rows[i]),
          ),
        ),
      ),
    ]);
  }

  Widget _statChip(String val, String label, Color color) =>
      Column(mainAxisSize: MainAxisSize.min, children: [
        Text(val,
            style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                letterSpacing: -0.2,
                color: color)),
        const SizedBox(height: 2),
        Text(label,
            style: TextStyle(
                fontSize: 10,
                color: color.withOpacity(0.7),
                fontWeight: FontWeight.w500)),
      ]);

  Widget _vDivider() => Container(
      height: 22, width: 0.5,
      color: _cAccent.withOpacity(0.12));
}

// ════════════════════════════════════════════════════════════
//  FEE CARD
// ════════════════════════════════════════════════════════════
class _FeeCard extends StatefulWidget {
  final Map<String,dynamic>    row;
  final Color card, border, textPri, textSec, textTert;
  final bool isDark;
  final VoidCallback            onPay;
  final Future<void> Function() onUndo;

  const _FeeCard({
    super.key,
    required this.row,
    required this.card,   required this.border,
    required this.textPri, required this.textSec,
    required this.textTert, required this.isDark,
    required this.onPay,  required this.onUndo,
  });

  @override
  State<_FeeCard> createState() => _FeeCardState();
}

class _FeeCardState extends State<_FeeCard> {
  bool _expanded = false;
  bool _busy     = false;

  Color _statusColor(String st) {
    if (st == 'Paid')    return _cGreen;
    if (st == 'Partial') return _cAmber;
    return _cRed;
  }

  @override
  Widget build(BuildContext context) {
    final r    = widget.row;
    final name = r['name']         as String;
    final roll = r['roll']         as String;
    final st   = r['status']       as String;
    final subs = r['subjects']     as List<String>;
    final sf   = r['subjectFees']  as Map<String,int>;
    final ps   = r['paidSubjects'] as List<String>;
    final tot  = r['finalFee']     as int;
    final paid = r['paidAmount']   as int;
    final pend = r['pendingFees']  as int;
    final done = st == 'Paid';
    final monthPaid = r['monthPaidAmount'] as int;
    final sc   = _statusColor(st);

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: widget.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: widget.border, width: 0.5),
      ),
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              // Avatar
              Container(
                width: 40, height: 40,
                decoration: BoxDecoration(
                  color: sc.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Center(
                  child: Text(
                    name.isNotEmpty ? name[0].toUpperCase() : '?',
                    style: TextStyle(
                        color: sc,
                        fontWeight: FontWeight.w700,
                        fontSize: 16),
                  ),
                ),
              ),
              const SizedBox(width: 12),

              // Name + meta
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name,
                        style: TextStyle(
                            color: widget.textPri,
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            letterSpacing: -0.2),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 5, runSpacing: 4,
                      children: [
                        _pill('Roll $roll',
                            widget.textTert,
                            widget.isDark
                                ? Colors.white.withOpacity(0.06)
                                : const Color(0xFFF3F4F6)),
                        _pill('₹$tot total', _cAccent,
                            _cAccent.withOpacity(0.10)),
                        if (paid > 0)
                          _pill('₹$paid paid', _cGreen,
                              _cGreen.withOpacity(0.10)),
                        if (pend > 0)
                          _pill('₹$pend due', _cRed,
                              _cRed.withOpacity(0.10)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),

              // Actions
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                        color: sc.withOpacity(0.10),
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                            color: sc.withOpacity(0.25), width: 0.5)),
                    child: Text(st,
                        style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                            color: sc,
                            letterSpacing: 0.2)),
                  ),
                  const SizedBox(height: 8),

                  if (_busy)
                    const SizedBox(width: 22, height: 22,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: _cAccent))
                  else
                    Row(children: [
                      GestureDetector(
                        onTap: () =>
                            setState(() => _expanded = !_expanded),
                        child: Container(
                          width: 32, height: 32,
                          decoration: BoxDecoration(
                            color: widget.isDark
                                ? Colors.white.withOpacity(0.06)
                                : const Color(0xFFF3F4F6),
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                                color: widget.border, width: 0.5),
                          ),
                          child: Icon(
                              _expanded
                                  ? Icons.expand_less_rounded
                                  : Icons.expand_more_rounded,
                              size: 16,
                              color: widget.textTert),
                        ),
                      ),
                      const SizedBox(width: 6),

                      GestureDetector(
                        onTap: done && monthPaid == 0 ? null : () async {
                          if (_busy) return;
                          HapticFeedback.lightImpact();
                          if (done) {
                            setState(() => _busy = true);
                            try {
                              await widget.onUndo();
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          } else {
                            widget.onPay();
                          }
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 7),
                          decoration: BoxDecoration(
                            color: done
                                ? _cRed.withOpacity(0.10)
                                : _cAccent,
                            borderRadius: BorderRadius.circular(9),
                            border: done
                                ? Border.all(
                                color: _cRed.withOpacity(0.25),
                                width: 0.5)
                                : null,
                          ),
                          child: Text(
                            done ? (monthPaid > 0 ? 'Undo' : 'Paid') : 'Pay',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: done ? _cRed : Colors.white,
                                letterSpacing: -0.1),
                          ),
                        ),
                      ),
                    ]),
                ],
              ),
            ],
          ),
        ),

        // ── Expanded subject breakdown ─────────────────
        if (_expanded) ...[
          Container(height: 0.5, color: widget.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
            child: Column(
              children: [
                ...subs.map((s) {
                  final fee  = sf[s] ?? 0;
                  final isPd = ps.contains(s);
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Row(children: [
                      Container(
                        width: 22, height: 22,
                        decoration: BoxDecoration(
                          color: isPd
                              ? _cGreen.withOpacity(0.12)
                              : (widget.isDark
                              ? Colors.white.withOpacity(0.05)
                              : const Color(0xFFF3F4F6)),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Icon(
                          isPd
                              ? Icons.check_rounded
                              : Icons.remove_rounded,
                          size: 13,
                          color: isPd ? _cGreen : widget.textTert,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: Text(s,
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: isPd
                                  ? widget.textPri
                                  : widget.textTert))),
                      Text('₹$fee',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: isPd ? _cGreen : widget.textTert)),
                      const SizedBox(width: 8),
                      _pill(
                          isPd ? 'Paid' : 'Due',
                          isPd ? _cGreen : _cRed,
                          isPd
                              ? _cGreen.withOpacity(0.10)
                              : _cRed.withOpacity(0.10)),
                    ]),
                  );
                }),
                if (!done && monthPaid > 0)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: _busy ? null : () async {
                        setState(() => _busy = true);
                        try {
                          await widget.onUndo();
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                      child: const Text('Undo selected month'),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ]),
    );
  }

  Widget _pill(String t, Color fg, Color bg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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
class _SummaryTab extends StatefulWidget {          // ← changed to StatefulWidget
  final int total, paid, partial, unpaid, collected, due;
  final List<Map<String,dynamic>> rows;
  final Color card, border, textPri, textSec, textTert;
  final bool isDark;
  final VoidCallback onPdf;
  final Future<void> Function() onShare;            // ← NEW

  const _SummaryTab({
    required this.total,     required this.paid,
    required this.partial,   required this.unpaid,
    required this.collected, required this.due,
    required this.rows,
    required this.card,      required this.border,
    required this.textPri,   required this.textSec,
    required this.textTert,  required this.isDark,
    required this.onPdf,     required this.onShare, // ← NEW
  });

  @override
  State<_SummaryTab> createState() => _SummaryTabState();
}

class _SummaryTabState extends State<_SummaryTab> {
  bool _sharing = false;

  @override
  Widget build(BuildContext context) {
    final pct = widget.total == 0 ? 0.0 : widget.paid / widget.total;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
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
            childAspectRatio: 1.65,
            children: [
              _miniStatCard('${widget.total}',   'STUDENTS', Icons.people_alt_rounded,  _cAccent),
              _miniStatCard('${widget.paid}',    'PAID',     Icons.check_circle_rounded, _cGreen),
              _miniStatCard('${widget.partial}', 'PARTIAL',  Icons.pending_rounded,      _cAmber),
              _miniStatCard('${widget.unpaid}',  'UNPAID',   Icons.cancel_rounded,       _cRed),
            ],
          ),
          const SizedBox(height: 10),

          // ── Collected / Due banners ────────────────────
          Row(children: [
            Expanded(child: _bigBanner(
                'MONTH PAID', '₹${widget.collected}', _cAccent,
                Icons.check_circle_rounded)),
            const SizedBox(width: 10),
            Expanded(child: _bigBanner(
                'TOTAL DUE', '₹${widget.due}', _cRed,
                Icons.warning_amber_rounded)),
          ]),
          const SizedBox(height: 16),

          // ── Progress ──────────────────────────────────
          _sectionHeader('Collection Progress'),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: widget.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: widget.border, width: 0.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                        '${(pct * 100).toStringAsFixed(1)}% fully paid',
                        style: TextStyle(
                            color: widget.textPri,
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            letterSpacing: -0.3)),
                    Text('${widget.paid} / ${widget.total}',
                        style: TextStyle(
                            color: widget.textTert,
                            fontSize: 12,
                            fontWeight: FontWeight.w600)),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: pct,
                    minHeight: 8,
                    backgroundColor: _cRed.withOpacity(0.10),
                    valueColor:
                    const AlwaysStoppedAnimation(_cAccent),
                  ),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  _dotLegend(_cAccent, 'Paid'),
                  const SizedBox(width: 14),
                  _dotLegend(_cAmber, 'Partial'),
                  const SizedBox(width: 14),
                  _dotLegend(_cRed, 'Unpaid'),
                ]),
              ],
            ),
          ),

          // ── Pending list ──────────────────────────────
          if (widget.partial + widget.unpaid > 0) ...[
            const SizedBox(height: 20),
            _sectionHeader('Pending / Partial'),
            const SizedBox(height: 10),
            ...widget.rows
                .where((r) => r['status'] != 'Paid')
                .map((r) => _pendingTile(r)),
          ],

          const SizedBox(height: 20),

          // ── PDF print button ──────────────────────────
          GestureDetector(
            onTap: widget.onPdf,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: widget.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: widget.border, width: 0.5),
              ),
              child: Row(children: [
                Container(
                  width: 38, height: 38,
                  decoration: BoxDecoration(
                    color: _cAccent.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(
                      Icons.picture_as_pdf_rounded,
                      color: _cAccent, size: 19),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Generate PDF Report',
                        style: TextStyle(
                            color: widget.textPri,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2)),
                    const SizedBox(height: 2),
                    Text('Download fee summary',
                        style: TextStyle(
                            color: widget.textTert, fontSize: 11)),
                  ],
                )),
                Icon(Icons.chevron_right_rounded,
                    color: widget.textTert, size: 20),
              ]),
            ),
          ),
          const SizedBox(height: 10),

          // ── NEW: Share PDF via WhatsApp ───────────────
          GestureDetector(
            onTap: _sharing
                ? null
                : () async {
              setState(() => _sharing = true);
              await widget.onShare();
              if (mounted) setState(() => _sharing = false);
            },
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: widget.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: _cWAGreen.withOpacity(0.25), width: 0.5),
              ),
              child: Row(children: [
                Container(
                  width: 38, height: 38,
                  decoration: BoxDecoration(
                    color: _cWAGreen.withOpacity(0.10),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: _sharing
                      ? const Padding(
                      padding: EdgeInsets.all(10),
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: _cWAGreen))
                      : const Icon(Icons.share_rounded,
                      color: _cWAGreen, size: 19),
                ),
                const SizedBox(width: 14),
                Expanded(child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        _sharing ? 'Preparing PDF…' : 'Share PDF on WhatsApp',
                        style: TextStyle(
                            color: widget.textPri,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2)),
                    const SizedBox(height: 2),
                    Text('Send fee report via WhatsApp',
                        style: TextStyle(
                            color: widget.textTert, fontSize: 11)),
                  ],
                )),
                Icon(Icons.chevron_right_rounded,
                    color: widget.textTert, size: 20),
              ]),
            ),
          ),

          const SizedBox(height: 16),
        ],
      ),
    );
  }

  Widget _miniStatCard(
      String value, String label, IconData icon, Color color) {
    final bg = widget.isDark
        ? color.withOpacity(0.15)
        : color.withOpacity(0.08);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: widget.border, width: 0.5),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34, height: 34,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Icon(icon, color: color, size: 17),
          ),
          const Spacer(),
          Text(value,
              style: TextStyle(
                  color: widget.textPri,
                  fontWeight: FontWeight.w700,
                  fontSize: 20,
                  letterSpacing: -0.5)),
          const SizedBox(height: 2),
          Text(label,
              style: TextStyle(
                  color: widget.textTert,
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4)),
        ],
      ),
    );
  }

  Widget _bigBanner(
      String label, String value, Color color, IconData icon) =>
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(children: [
          Expanded(child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label,
                  style: const TextStyle(
                      color: Colors.white60,
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.6)),
              const SizedBox(height: 4),
              Text(value,
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.5)),
            ],
          )),
          Icon(icon, color: Colors.white24, size: 32),
        ]),
      );

  Widget _sectionHeader(String title) => Text(title,
      style: TextStyle(
          color: widget.textPri,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2));

  Widget _dotLegend(Color color, String label) => Row(
    children: [
      Container(
          width: 8, height: 8,
          decoration: BoxDecoration(
              color: color, shape: BoxShape.circle)),
      const SizedBox(width: 5),
      Text(label,
          style: TextStyle(
              fontSize: 10,
              color: widget.textTert,
              fontWeight: FontWeight.w500)),
    ],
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
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: widget.card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: widget.border, width: 0.5),
      ),
      child: Row(children: [
        Container(
          width: 34, height: 34,
          decoration: BoxDecoration(
            color: color.withOpacity(0.12),
            borderRadius: BorderRadius.circular(9),
          ),
          child: Center(
            child: Text(
              name.isNotEmpty ? name[0].toUpperCase() : '?',
              style: TextStyle(
                  color: color,
                  fontWeight: FontWeight.w700,
                  fontSize: 14),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(name,
                  style: TextStyle(
                      color: widget.textPri,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      letterSpacing: -0.2)),
              if (dueSubs.isNotEmpty)
                Text('Due: $dueSubs',
                    style: TextStyle(
                        fontSize: 11, color: widget.textTert),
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
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                    letterSpacing: -0.2)),
            Container(
              padding: const EdgeInsets.symmetric(
                  horizontal: 7, vertical: 2),
              decoration: BoxDecoration(
                color: color.withOpacity(0.10),
                borderRadius: BorderRadius.circular(6),
              ),
              child: Text(r['status'] as String,
                  style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                      color: color)),
            ),
          ],
        ),
      ]),
    );
  }
}

// ── Sheet info chip ───────────────────────────────────────
Widget _infoChip(String t, Color color, bool isDark) =>
    Container(
      padding: const EdgeInsets.symmetric(
          horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
          color: color.withOpacity(isDark ? 0.15 : 0.08),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
              color: color.withOpacity(0.25), width: 0.5)),
      child: Text(t,
          style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: color)),
    );
