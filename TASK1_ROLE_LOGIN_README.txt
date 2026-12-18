EDUMANAGE - DAY 3 TASK 1 - ROLE-BASED LOGIN FOUNDATION

This patch is based on the current GitHub master after Day 2 Task 6.
It adds role selection, assigned ID sign-in, central routing, a server-verified
membership check for managed users, and two minimal verified-account pages.
It does NOT create actual teacher/student accounts yet, expose owner data to
them, add their real modules, or implement password change/reset by owner.
The next task is trusted account provisioning.

INSTALL (Windows PowerShell, in your existing project folder)
1. Commit/back up your existing changes FIRST. Run git status.
2. Create a separate branch if starting ERP changes:
   git switch -c feature/erp-v2
   (If it already exists, use git switch feature/erp-v2.)
3. Download this zip to Downloads. Then, from the project root:
   Expand-Archive -LiteralPath "$env:USERPROFILE\Downloads\EduManage_Day3_Task1_Role_Login.zip" -DestinationPath . -Force
   This overwrites only files present in the zip, NOT the other files in lib.
   If the download is in a different location, replace the path.
4. Run:
   flutter pub get
   flutter analyze
   flutter test test/portal_identity_test.dart
   flutter run -d chrome

FIRST TEST: owner login
- Open the app. Choose Owner. Sign in normally (email/password or Google).
- Verify existing students, fees, marks, attendance and owner sync.
- Logout; login again. Try a fresh app run and existing owner offline access.
- Select Teacher/Student to confirm the correct ID input appears.
- Try a made-up ID/password. It must be rejected.
- The normal login path does not open a dashboard based on the selected tab.

STOP BEFORE REAL ACCOUNT TESTING: FIRESTORE RULES
Do NOT deploy a full replacement rules file blindly. Share the actual current
Firestore Rules with your developer for review first, especially any recursive
wildcard rules. Firebase allows a request if ANY matching allow rule grants it.
A deny in one match cannot override another allow. Keep owner data protected.
The following example only shows required new membership permissions,
inside the existing match /databases/{database}/documents block:

  match /portal_access/{uid} {
    allow get: if request.auth != null && request.auth.uid == uid;
    allow list, create, update, delete: if false;
  }

Only Admin SDK or authorized Firebase Console administrators create/modify
these documents. Review all existing rules to ensure no broader grant makes
this collection writable. Existing users/{ownerUid} and every owner
subcollection must remain own-UID only, with direct owner app data access
denied to managed accounts even if they change their login email. A suitable
owner-only guard to adapt after reviewing actual rules is:

  function isOwnerAccount(ownerUid) {
    return request.auth != null
      && request.auth.uid == ownerUid
      && request.auth.token.email is string
      && !request.auth.token.email.matches('.*@login[.]edumanage[.]invalid$')
      && !exists(/databases/$(database)/documents/portal_access/$(request.auth.uid));
  }

Do not use this as a drop-in replacement for the complete rules. Existing
owner-specific read/write conditions and field validation must be preserved.
The deny/allow behavior must be verified before any real teacher/student data
access is enabled. The role tabs are not a security boundary.

OPTIONAL MANUAL CONNECTION TEST (dummy institute only, after rules review)
A. Firebase Authentication > Users: manually create one dummy account with
   email edu-t-test00000001@login.edumanage.invalid, strong unique password.
   The managed email is a synthetic internal alias, not an actual mailbox.
   Test the alias with your Firebase project; it has not been live-verified.
   Copy its Firebase UID from the Users list.
B. In Firestore create collection portal_access, document ID = that Auth UID.
   Fields:
     uid        string    (same teacher Auth UID)
     role       string    teacher
     loginId    string    EDU-T-TEST00000001
     ownerUid   string    (a dummy coaching owner's Firebase Auth UID)
     active     boolean   true
C. Log out of owner, select Teacher, sign in with EDU-T-TEST00000001 and
   that password. You should see the linked teacher landing page, not the
   Owner Dashboard. Change active to false in Console while online and
   confirm that access is blocked. Restore true only for the dummy test.
D. Student test: use edu-s-test00000002@login.edumanage.invalid and
   EDU-S-TEST00000002. Same link fields, with role student, and an additional
   studentId (string) equal to an existing dummy student record's document ID.
E. Clear or disable dummy test accounts once tests are complete.

SECURITY AND LIMITATIONS
- Existing owner database and Hive modules untouched. Owners use their own UID.
- Managed accounts must use reserved ID aliases and match a server-confirmed
  portal_access document with the exact role, login ID, Firebase UID, active flag,
  owner UID and student record ID (for students).
- Choosing a tab does not grant permissions; accounts with managed aliases
  cannot fall back to owner routing if a membership is missing.
- If a malicious user changes its Auth email, server rules must still deny
  access based on the membership UID. The client can never be the security
  boundary. The actual deployed rules could not be inspected here.
- No teacher/student reads of owner collections are added in this task.
- Future server-side account creation must use globally unique, random IDs,
  secure passwords and owner authorization. Never store plaintext passwords
  in Firestore, source code, or app preferences. Owner-driven resets and
  temporary password change are left for the provisioning task.
- No Flutter SDK is installed in the preparation environment. Source structure
  was checked; actual compilation and unit test execution must happen locally.
