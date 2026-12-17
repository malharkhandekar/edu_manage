import 'package:cloud_firestore/cloud_firestore.dart';
import 'user_services.dart';

/// The student's document ID is permanent. A roll is unique within a class,
/// and may be edited or move with a student to another class.
///
/// Updated clients coordinate through a shared per-account revision document.
/// Allocation is online-only: a cached query or a timestamp cannot guarantee
/// uniqueness when several devices are working at the same time.
class StudentRollService {
  static const int _maxRoll = 2147483647;
  static const int _retry = -1;
  static const int _missingStudent = -2;
  static const int _staleStudent = -3;
  static const int _duplicateRoll = -4;
  static const int _rollLimit = -5;

  static int? parseRoll(dynamic value) {
    if (value is num) {
      if (!value.isFinite || value <= 0 || value > _maxRoll ||
          value != value.truncate()) {
        return null;
      }
      return value.toInt();
    }
    final text = value?.toString().trim() ?? '';
    if (!RegExp(r'^[0-9]+$').hasMatch(text)) return null;
    final parsed = int.tryParse(text, radix: 10);
    if (parsed == null || parsed <= 0 || parsed > _maxRoll) return null;
    return parsed;
  }

  static CollectionReference<Map<String, dynamic>> _collection(String name) =>
      UserService.userCollection(name)
      as CollectionReference<Map<String, dynamic>>;

  static int _revision(Map<String, dynamic>? data) =>
      (data?['revision'] as num?)?.toInt() ?? 0;

  static int _highestRoll(
      Iterable<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    var highest = 0;
    for (final doc in docs) {
      final roll = parseRoll(doc.data()['roll']);
      if (roll != null && roll > highest) highest = roll;
    }
    return highest;
  }

  static Map<String, int> _counters(Map<String, dynamic>? data) {
    final raw = data?['lastRollByClass'];
    if (raw is! Map) return <String, int>{};
    final counters = <String, int>{};
    for (final entry in raw.entries) {
      final roll = parseRoll(entry.value);
      if (roll != null) counters[entry.key.toString()] = roll;
    }
    return counters;
  }

  static void _rememberRoll(Map<String, int> counters,
      String studentClass, int roll) {
    if (roll > (counters[studentClass] ?? 0)) {
      counters[studentClass] = roll;
    }
  }

  /// Creates a new student with a unique ID and the next unused roll.
  static Future<int> addStudent(Map<String, dynamic> data) {
    return _save(
      data: data,
      targetClass: data['class']?.toString() ?? '',
    );
  }

  /// Updates the same student document; never creates a replacement student.
  static Future<int> editStudent({
    required String studentId,
    required String originalClass,
    required dynamic originalRoll,
    required String targetClass,
    required int roll,
    required Map<String, dynamic> changes,
  }) {
    if (parseRoll(roll) == null) {
      throw Exception('Enter a valid positive roll number.');
    }
    return _save(
      data: changes,
      targetClass: targetClass,
      studentId: studentId,
      originalClass: originalClass,
      originalRoll: originalRoll,
      requestedRoll: roll,
    );
  }

  static Future<int> _save({
    required Map<String, dynamic> data,
    required String targetClass,
    String? studentId,
    String? originalClass,
    dynamic originalRoll,
    int? requestedRoll,
  }) async {
    if (targetClass.trim().isEmpty) {
      throw Exception('Please select a class.');
    }
    final students = _collection('students');
    final guard = _collection('roll_counters').doc('allocation');
    final isEdit = studentId != null;
    final studentRef = isEdit ? students.doc(studentId) : students.doc();

    // A fresh server query is needed to account for legacy students whose
    // rolls were created before the counter existed. If another updated
    // device commits after this revision is read, retry with a fresh query.
    for (var attempt = 0; attempt < 5; attempt++) {
      final before = await guard.get(const GetOptions(source: Source.server));
      final revision = _revision(before.data());
      final classmates = await students
          .where('class', isEqualTo: targetClass)
          .get(const GetOptions(source: Source.server));

      // Return validation outcomes from the transaction instead of throwing.
      // FlutterFire Web can wrap Dart callback exceptions in a generic JS error.
      final result = await FirebaseFirestore.instance.runTransaction<int>(
              (transaction) async {
            final currentGuard = await transaction.get(guard);
            if (_revision(currentGuard.data()) != revision) {
              return _retry;
            }

            final counters = _counters(currentGuard.data());
            final highest = _highestRoll(classmates.docs);
            _rememberRoll(counters, targetClass, highest);
            int roll;

            if (isEdit) {
              final currentStudent = await transaction.get(studentRef);
              if (!currentStudent.exists) {
                return _missingStudent;
              }
              final current = currentStudent.data()!;
              final oldClass = current['class']?.toString() ?? '';
              final oldRoll = parseRoll(current['roll']);
              if (oldClass != originalClass || oldRoll != parseRoll(originalRoll)) {
                return _staleStudent;
              }

              roll = requestedRoll!;
              for (final other in classmates.docs) {
                if (other.id != studentRef.id &&
                    parseRoll(other.data()['roll']) == roll) {
                  return _duplicateRoll;
                }
              }
              if (oldClass.isNotEmpty && oldRoll != null) {
                _rememberRoll(counters, oldClass, oldRoll);
              }
              transaction.update(studentRef, {
                ...data,
                'class': targetClass,
                'roll': roll,
              });
            } else {
              final lastRoll = counters[targetClass] ?? 0;
              if (lastRoll >= _maxRoll) {
                return _rollLimit;
              }
              roll = lastRoll + 1;
              // Auto-ID is independent of the human-readable roll number.
              transaction.set(studentRef, {
                ...data,
                'class': targetClass,
                'studentId': studentRef.id,
                'roll': roll,
              });
            }

            // Both the guard and the student update commit together.
            _rememberRoll(counters, targetClass, roll);
            transaction.set(guard, {
              'revision': revision + 1,
              'lastRollByClass': counters,
              'updatedAt': FieldValue.serverTimestamp(),
            }, SetOptions(merge: true));
            return roll;
          });

      // Throw only outside the Firebase callback so the screen receives a
      // readable message on Web as well as Android.
      if (result == _retry) continue;
      if (result == _missingStudent) {
        throw Exception('This student no longer exists.');
      }
      if (result == _staleStudent) {
        throw Exception('Student class or roll has changed. Reopen the edit screen.');
      }
      if (result == _duplicateRoll) {
        throw Exception('Roll $requestedRoll already exists in $targetClass. Choose another roll number.');
      }
      if (result == _rollLimit) {
        throw Exception('Roll number limit reached for $targetClass.');
      }
      return result;
    }
    throw Exception('Unable to reserve a roll number. Please try again.');
  }
}
