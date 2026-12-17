import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/local/fee_logic.dart';
import '../lib/local/local_types.dart';

void main() {
  test('temporary rolls are not permanent roll numbers', () {
    expect(parseLocalRoll('TEMP-Ab12Cd'), isNull);
    expect(parseLocalRoll('8'), 8);
    expect(parseLocalRoll(9), 9);
    expect(parseLocalRoll('0'), isNull);
    expect(parseLocalRoll(3.5), isNull);
  });

  test('local overlay preserves the student ID and confirmed fields', () {
    final records = emptyCollections();
    records['students']!['student1'] = {'name': 'Old name', 'roll': 4};
    applyPatches(records, [
      const LocalPatch('students', 'student1', {'name': 'New name'}),
    ]);
    expect(records['students']!['student1'], {'name': 'New name', 'roll': 4});
  });

  test('timestamp round trip', () {
    final original = Timestamp.fromMillisecondsSinceEpoch(1800000000000);
    final result = decodeLocal(encodeLocal({'date': original})) as Map;
    expect((result['date'] as Timestamp).millisecondsSinceEpoch,
        original.millisecondsSinceEpoch);
  });

  test('installments accumulate across months and undo only one month', () {
    final db = emptyCollections();
    const sid = 'student1';
    db['students']![sid] = {
      'fees': 2000, 'pendingFees': 2000, 'subjects': ['Math'],
      'subjectFees': {'Math': 2000},
    };

    List<LocalPatch> plan(String op, int month, int? amount, {int? undo}) =>
        feePlan(uid: 'test', sid: sid, student: db['students']![sid]!,
            records: db['fees']!, month: month, year: 2026, opId: op,
            amount: amount, chosenSubjects: ['Math'], expectedUndoAmount: undo);

    applyPatches(db, plan('p1', 11, 500));
    expect(db['students']![sid]!['pendingFees'], 1500);
    expect(plan('p1', 11, 500), isEmpty);
    applyPatches(db, plan('p2', 12, 700));
    expect(db['students']![sid]!['pendingFees'], 800);
    expect(() => plan('overpay', 12, 801), throwsStateError);
    applyPatches(db, plan('undo1', 12, null, undo: 700));
    expect(db['students']![sid]!['pendingFees'], 1500);
    expect(db['fees']!.length, 1);
    expect(db['fees']!.values.first['paidAmount'], 500);
  });
}
