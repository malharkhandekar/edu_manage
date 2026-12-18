import 'package:flutter_test/flutter_test.dart';
import '../lib/services/portal_identity.dart';

void main() {
  const teacherId = 'EDU-T-TEST00000001';
  const studentId = 'EDU-S-TEST00000002';
  const teacherEmail = 'edu-t-test00000001@login.edumanage.invalid';
  const studentEmail = 'edu-s-test00000002@login.edumanage.invalid';
  Map<String, dynamic> teacherLink() => {
    'uid': 'teacher-uid', 'loginId': teacherId,
    'role': 'teacher', 'ownerUid': 'owner-uid', 'active': true,
  };

  test('teacher login normalizes ID and uses the managed namespace', () {
    expect(PortalIdentity.emailForId('  edu-t-test00000001  ', PortalRole.teacher), teacherEmail);
    expect(PortalIdentity.idForEmail(teacherEmail), teacherId);
  });

  test('teacher ID cannot be used on the student or owner tabs', () {
    expect(PortalIdentity.emailForId(teacherId, PortalRole.student), isNull);
    expect(PortalIdentity.emailForId(teacherId, PortalRole.owner), isNull);
    expect(PortalIdentity.emailForId('EDU-T-001', PortalRole.teacher), isNull);
    expect(PortalIdentity.isManagedEmail('teacher@example.com'), isFalse);
  });

  test('teacher membership must match the signed-in identity', () {
    final data = teacherLink();
    final access = PortalAccess.parse(uid: 'teacher-uid', email: teacherEmail, data: data);
    expect(access?.role, PortalRole.teacher);
    expect(access?.ownerUid, 'owner-uid');
    expect(PortalAccess.parse(uid: 'different-uid', email: teacherEmail, data: data), isNull);
    expect(PortalAccess.parse(uid: 'teacher-uid', email: teacherEmail, data: {...data, 'active': false}), isNull);
    expect(PortalAccess.parse(uid: 'teacher-uid', email: teacherEmail, data: null), isNull);
    expect(PortalAccess.parse(uid: 'teacher-uid', email: teacherEmail, data: {...data, 'role': 'owner'}), isNull);
    expect(PortalAccess.parse(uid: 'teacher-uid', email: teacherEmail, data: {...data, 'ownerUid': 'teacher-uid'}), isNull);
  });

  test('student membership must include its existing student document ID', () {
    final link = <String,dynamic>{
      'uid': 'student-uid', 'loginId': studentId,
      'role': 'student', 'ownerUid': 'owner-uid', 'active': true,
    };
    expect(PortalAccess.parse(uid: 'student-uid', email: studentEmail, data: link), isNull);
    final access = PortalAccess.parse(uid: 'student-uid', email: studentEmail,
        data: {...link, 'studentId': 'existing-student-document'});
    expect(access?.role, PortalRole.student);
    expect(access?.studentId, 'existing-student-document');
  });

  test('friendly student ID is case insensitive and accepts optional .com', () {
    const alias='malhar.0001@MA';
    const internal='s.malhar.0001.ma@login.edumanage.invalid';
    expect(PortalIdentity.emailForId('MALHAR.0001@ma.COM', PortalRole.student), internal);
    expect(PortalIdentity.emailForId(alias, PortalRole.student), internal);
    expect(PortalIdentity.idForEmail(internal),alias);
    expect(PortalIdentity.emailForId(alias, PortalRole.teacher),isNull);
    expect(PortalIdentity.emailForId(alias, PortalRole.owner),isNull);
    expect(PortalIdentity.emailForId('malhar.1@MA', PortalRole.student),isNull);
  });
}
