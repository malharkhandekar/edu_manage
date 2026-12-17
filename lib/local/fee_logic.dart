import 'package:cloud_firestore/cloud_firestore.dart';
import 'local_types.dart';

int feeInt(dynamic value) => value is num
    ? value.toInt()
    : int.tryParse(value?.toString() ?? '') ?? 0;

int nonNegative(int value) => value < 0 ? 0 : value;

Map<String, int> subjectFeeMap(Map<String, dynamic> student) {
  final raw = student['subjectFees'];
  if (raw is! Map) return <String, int>{};
  return raw.map<String, int>((key, value) =>
      MapEntry(key.toString(), nonNegative(feeInt(value))));
}

List<String> subjectList(Map<String, dynamic> student) =>
    (student['subjects'] as List? ?? const [])
        .map((value) => value.toString()).toList();

int netCourseFee(Map<String, dynamic> student) {
  final gross = subjectFeeMap(student).values.fold<int>(0, (a, b) => a + b);
  return nonNegative(student['fees'] == null
      ? gross - nonNegative(feeInt(student['discount']))
      : feeInt(student['fees']));
}

int recordPaid(Map<String, dynamic> record) =>
    nonNegative(feeInt(record['paidAmount']));

bool recordInMonth(Map<String, dynamic> record, int month, int year) =>
    feeInt(record['month']) == month && feeInt(record['year']) == year;

String courseStatus(int total, int paid) =>
    paid >= total ? 'Paid' : paid > 0 ? 'Partial' : 'Unpaid';

// Legacy records contain only a paid-subject list. Reconstruct a conservative
// allocation, never assigning more money than the recorded installment.
Map<String, int> recordSubjectPayments(
    Map<String, dynamic> record, Map<String, int> subjectFees) {
  final result = <String, int>{};
  var left = recordPaid(record);
  final raw = record['subjectPayments'];
  if (raw is Map) {
    for (final entry in raw.entries) {
      final subject = entry.key.toString();
      if (!subjectFees.containsKey(subject)) continue;
      final amount = nonNegative(feeInt(entry.value));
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

Map<String, int> allSubjectPayments(
    Iterable<Map<String, dynamic>> records, Map<String, int> subjectFees) {
  final result = <String, int>{};
  for (final record in records) {
    for (final entry in recordSubjectPayments(record, subjectFees).entries) {
      result.update(entry.key, (old) => old + entry.value,
          ifAbsent: () => entry.value);
    }
  }
  return result;
}

/// One calculation for both optimistic local display and server transaction.
/// Throws before any write when validation of the payment fails.
List<LocalPatch> feePlan({
  required String uid,
  required String sid,
  required LocalRecord student,
  required Map<String, LocalRecord> records,
  required int month,
  required int year,
  required String opId,
  required int? amount,
  required List<String> chosenSubjects,
  required int? expectedUndoAmount,
}) {
  final courseFee = netCourseFee(student);
  final coursePaid = records.values.fold<int>(0,(a,r)=>a+recordPaid(r));
  final revision = feeInt(student['feeRevision']);
  final monthId = '${sid}_${year}_${month.toString().padLeft(2,'0')}';
  final selected = records.entries.where((e)=>recordInMonth(e.value,month,year)).toList();
  if (amount == null) {
    final undoAmount = selected.fold<int>(0,(a,e)=>a+recordPaid(e.value));
    if (undoAmount != expectedUndoAmount || undoAmount <= 0) {
      throw StateError('Selected month payment changed. Review before undo.');
    }
    return [
      for (final e in selected) LocalPatch('fees',e.key,null),
      LocalPatch('students',sid,{
        'pendingFees':nonNegative(courseFee-coursePaid+undoAmount),
        'feeRevision':revision+1,
      }),
    ];
  }
  final prior = records[monthId] ?? <String,dynamic>{};
  final ids = List<String>.from(prior['paymentIds'] ?? const []);
  final amounts = Map<String,dynamic>.from(prior['paymentAmounts'] as Map? ?? const {});
  if (ids.contains(opId)) {
    if (feeInt(amounts[opId]) != amount) throw StateError('Payment ID already used.');
    return [];
  }
  final pending = nonNegative(courseFee-coursePaid);
  if (amount <= 0 || amount > pending) {
    throw StateError('Payment exceeds remaining course fees (₹$pending). Check the actual receipt.');
  }
  final subFees = subjectFeeMap(student);
  final subjects = subjectList(student).toSet();
  if (chosenSubjects.any((s)=>!subjects.contains(s))) {
    throw StateError('Student subjects changed. Review payment.');
  }
  final accumulated = allSubjectPayments(records.values,subFees);
  final allocations = recordSubjectPayments(prior,subFees);
  var left=amount;
  for (final s in chosenSubjects.toSet()) {
    final due=nonNegative((subFees[s]??0)-(accumulated[s]??0));
    final allocated=due<left?due:left;
    if (allocated>0) allocations.update(s,(v)=>v+allocated,ifAbsent:()=>allocated);
    left-=allocated;
  }
  ids.add(opId);
  amounts[opId]=amount;
  return [
    LocalPatch('fees',monthId,{
      'studentId':sid,'month':month,'year':year,
      'paidSubjects':allocations.entries.where((e)=>e.value>=(subFees[e.key]??0)).map((e)=>e.key).toList(),
      'subjectPayments':allocations,
      'paidAmount':recordPaid(prior)+amount,
      'paymentIds':ids,'paymentAmounts':amounts,
      'userId':uid,'status':courseStatus(courseFee,coursePaid+amount),
      'date':Timestamp.now(),
    }),
    LocalPatch('students',sid,{
      'pendingFees':nonNegative(courseFee-coursePaid-amount),
      'feeRevision':revision+1,
    }),
  ];
}
