/// The ID format shared with the future trusted account provisioning backend.
enum PortalRole { owner, teacher, student }

class PortalIdentity {
  PortalIdentity._();

  // Reserved, non-deliverable email namespace. Only the trusted provisioning
  // process should create these Auth accounts. Do not send email to this domain.
  static const managedDomain = 'login.edumanage.invalid';

  static final _idPattern = RegExp(r'^EDU-([TS])-[A-Z0-9]{12}$');

  static String normalize(String id) => id.trim().toUpperCase();

  static PortalRole? roleForId(String id) {
    final match = _idPattern.firstMatch(normalize(id));
    if (match == null) return null;
    return match.group(1) == 'T' ? PortalRole.teacher : PortalRole.student;
  }

  static bool isManagedEmail(String? email) =>
      email != null && email.trim().toLowerCase().endsWith('@$managedDomain');

  static String? idForEmail(String? email) {
    if (!isManagedEmail(email)) return null;
    final normalized = normalize(email!.trim().split('@').first);
    return roleForId(normalized) != null ? normalized : null;
  }

  static String? emailForId(String id, PortalRole selectedRole) {
    final normalized = normalize(id);
    if (selectedRole == PortalRole.owner ||
        roleForId(normalized) != selectedRole) return null;
    return '${normalized.toLowerCase()}@$managedDomain';
  }
}

/// A managed user's link, validated against the signed-in Auth identity.
/// The backend (or Firebase console for a controlled test) owns this document.
class PortalAccess {
  final PortalRole role;
  final String ownerUid;
  final String loginId;
  final String? studentId;

  const PortalAccess({
    required this.role,
    required this.ownerUid,
    required this.loginId,
    this.studentId,
  });

  static PortalAccess? parse({
    required String uid,
    required String? email,
    required Map<String, dynamic>? data,
  }) {
    final loginId = PortalIdentity.idForEmail(email);
    if (loginId == null || data == null || data['active'] != true) return null;
    final role = PortalIdentity.roleForId(loginId);
    if (role == null || role == PortalRole.owner) return null;
    final expectedRole = role == PortalRole.teacher ? 'teacher' : 'student';
    final ownerUid = data['ownerUid'];
    final studentId = data['studentId'];
    if (data['uid'] != uid ||
        data['role'] != expectedRole ||
        data['loginId'] != loginId ||
        ownerUid is! String ||
        ownerUid.trim().isEmpty ||
        ownerUid.contains('/') ||
        ownerUid == uid) return null;
    if (role == PortalRole.student &&
        (studentId is! String || studentId.trim().isEmpty ||
            studentId.contains('/'))) return null;
    return PortalAccess(
      role: role,
      ownerUid: ownerUid,
      loginId: loginId,
      studentId: role == PortalRole.student ? studentId as String : null,
    );
  }
}
