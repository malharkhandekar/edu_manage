EDUMANAGE - RENDER BACKEND BRIDGE (DAY 6 WORKING BASE)
===================================================
Changed-files patch, NOT a complete app. For feature/erp-v2 after Day 6
part 1. Save your current working changes first; do not apply on master.
No Firebase database migration, no UI changes, no new Flutter dependency.
Firebase Auth, Firestore, Hive, existing data schema and Cloud Functions
emulator support are retained. Render runs the same server-side callables
through a Firebase-compatible HTTPS API. No Blaze upgrade is required
for this architecture, subject to Firebase Spark and Render Free quotas.

IMPORTANT: This is a testing candidate, not a production approval.
Do not upload actual student records or distribute a live APK before
passing integration and access-control tests. Existing Firebase project
edu-manage-9679c is blocked by default on the Render backend to prevent
accidental live access. Never share service account keys in chat, GitHub,
Flutter assets or APK. A leaked key can impersonate users; revoke it.
No service account credentials are included in this ZIP.

STEP 1 - INSTALL ON WINDOWS
---------------------------
Stop Flutter and any running emulator. In PowerShell, from your project
root (the directory with pubspec.yaml), inspect git status and preserve
all earlier changes in a private backup/checkpoint. Inspect diffs before
committing. Never stage service account keys, .env files or node_modules.
If you applied Day 6 Part 2 separately, preserve its package-lock and
newer package versions before this patch; this patch is based on Part 1.

  Add-Type -AssemblyName System.Windows.Forms
  $dialog = New-Object System.Windows.Forms.OpenFileDialog
  $dialog.Title = "Select EduManage Render update ZIP"
  $dialog.Filter = "ZIP Files (*.zip)|*.zip"
  if ($dialog.ShowDialog() -ne "OK") { throw "No ZIP selected" }
  Expand-Archive -LiteralPath $dialog.FileName -DestinationPath . -Force -ErrorAction Stop
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\tools\Apply-RenderTransport.ps1
  if ($LASTEXITCODE -ne 0) { throw "Dart migration failed; stop here." }
  npm.cmd --prefix teacher_functions install
  npm.cmd --prefix teacher_functions run check
  npm.cmd --prefix teacher_functions test
  npm.cmd --prefix teacher_functions audit --omit=dev
  flutter pub get
  flutter test

Do not blindly use npm audit fix --force. Review runtime audit findings,
upgrade compatible dependencies and retest before an internet-facing
deployment. Node 22 is the declared supported runtime. The patch retains
the previous Firebase JS dependency ranges; no npm registry available
during patch testing. A package-lock is generated on your machine.

STEP 2 - TEST THE NEW SERVER WITH DEMO FIREBASE
----------------------------------------------
Terminal 1: fresh emulator session, use the CLI version that worked for
you. No Functions emulator in this test; do not import old emulator data.

  npx.cmd --yes --package=firebase-tools@15.24.0 firebase emulators:start --project demo-edumanage --config firebase.erp-emulator.json --only auth,firestore

Terminal 2: run the local Render-compatible server.

  $env:ERP_RENDER_EMULATOR = "true"
  $env:ERP_MAINTENANCE_TOKEN = "demo-local-only-token-000000000000000000"
  node .\teacher_functions\render_server.js

Terminal 3: after both processes are ready.

  $env:ERP_MAINTENANCE_TOKEN = "demo-local-only-token-000000000000000000"
  npm.cmd --prefix teacher_functions run test:render

Expected: same Day 4, Day 5, Day 6 integration PASS messages plus the
Render API PASS. The HTTP adapter tests use fake identities; actual
Auth/Firestore integration must pass locally. These tests create fake
users in the demo emulators, not the real Firebase project.
Repeat with fresh emulators if needed. Preserve the original Firebase
Functions emulator workflow: start --only auth,firestore,functions,
then flutter run -d chrome --dart-define=ERP_EMULATOR=true.
Emulator mode takes priority over any Render URL. Stop both local servers
before moving on. Never set ERP_RENDER_EMULATOR on Render.

STEP 3 - STAGING FIREBASE (NO REAL STUDENT DATA)
----------------------------------------------
Make a separate Spark Firebase project in Firebase Console. Enable
Authentication > Email/Password and create an empty Firestore database.
You may use email/password owner signup for testing; Google sign-in has
additional Android SHA/OAuth configuration if required. Register an
Android app with your current Android applicationId; register web only
if needed. In a SEPARATE local worktree or backup copy of your project,
run FlutterFire configure for that test project (after installing the
FlutterFire CLI if necessary). Preserve actual app configuration and
do not overwrite the live branch's Firebase config.

  firebase.cmd login
  firebase.cmd projects:list
  firebase.cmd deploy --project YOUR_STAGING_PROJECT_ID --config firebase.erp-production.json --only firestore:rules,firestore:indexes

Replace YOUR_STAGING_PROJECT_ID with your new staging project ID.
Wait for the attendance index to become ready. Do NOT deploy functions.
Do NOT deploy these rules to the old Firebase project blindly.

Firebase service account key:
Use a dedicated staging service account with Firebase Authentication
Admin and Cloud Datastore User permissions, not Owner/Editor, if your
Google Cloud IAM permits. Create its JSON key only for the protected
server (an ADC/workload identity setup is preferred for long-term
production). Never paste it into chat or save it inside your project.
For a dummy-only staging project, Firebase Console > Project settings >
Service accounts > Generate new private key may be used if permitted,
but note that this key is sensitive and may be broader than necessary.
If key creation is disabled, stop, do not bypass organization policy.

STEP 4 - GITHUB AND RENDER
-------------------------
After reviewing tests and audit, push your latest feature/erp-v2 to
GitHub. Check that teacher_functions/package-lock.json and all source
files are included, but secrets and node_modules are excluded.
Do not merge master simply to deploy.

  git status
  git diff --stat
  git add -- lib teacher_functions tools RENDER_SETUP_README.txt
  git diff --cached --stat
  git diff --cached --name-only
  git commit -m "Connect ERP backend to Render"
  git push -u origin feature/erp-v2

Only run git commit after inspecting the staged contents. If earlier
changes exist outside the paths above, commit them separately as needed.

Open https://dashboard.render.com/ and sign in using GitHub, grant Render
access only to edu_manage. New > Web Service. Select:
  Repository: malharkhandekar/edu_manage
  Branch: feature/erp-v2
  Name: choose any available name (example: edumanage-erp)
  Language/Runtime: Node
  Root Directory: teacher_functions
  Build Command: npm ci
  Start Command: npm start
  Instance Type: Free
  Health Check Path: /healthz (in Advanced if shown)
  Node version: 22 via package.json engines, or NODE_VERSION=22

In Render Environment (server-side secrets):
  ERP_FIREBASE_PROJECT_ID     = your staging project ID
  FIREBASE_SERVICE_ACCOUNT_JSON = entire private JSON key (secret)
  ERP_MAINTENANCE_TOKEN       = independent random 32+ character secret
Optional:
  ERP_ALLOWED_ORIGINS        = exact comma-separated HTTPS web origins
  ERP_REQUIRE_APP_CHECK      = true only after configuring Firebase App Check
Do not set ERP_ALLOW_LIVE_FIREBASE for staging.
Android does not require ERP_ALLOWED_ORIGINS. Do not use a wildcard.
Use a password manager to generate a random maintenance token.
Never reuse the local test token in a hosted environment.

Click Deploy. When live, open your actual Render https://...onrender.com
URL + /healthz. Expected {"ok":true}. A health check means server started,
NOT that Firebase access, credentials or permission checks have passed.
No live user/record information is returned by health check.

STEP 5 - APK AGAINST STAGING
---------------------------
In the separate staging Flutter project copy, reconfigure:
  flutterfire configure --project=YOUR_STAGING_PROJECT_ID --platforms=android,web

Review the generated Firebase options and Android config for the correct
project; use a dedicated staging phone/profile and dummy data. Do not
clear the live app's data or uninstall it unless backed up.
Build against your real HTTPS Render URL (replace the example):

  flutter build apk --release --dart-define=ERP_RENDER_URL=https://YOUR-SERVICE.onrender.com

APK: build\app\outputs\flutter-apk\app-release.apk
No secret belongs in dart-define. Only the public URL.
The old APK cannot call Render; rebuild and reinstall the new APK.
Without ERP_RENDER_URL the app still uses Cloud Functions as before.
For web, only an exact configured HTTPS hosting origin is allowed.

Manual staging acceptance:
  - Create 2 fake institutes and owner accounts, add/sync fake students.
  - Create a teacher, share temporary credentials privately, first login
    must change password. Assign a class/subject, enable attendance/marks.
  - Teacher can take attendance/marks for assigned classes, but cannot
    see other classes, institute data, fees/revenue or private backups.
  - Generate student account, change temp password, verify own attendance,
    marks, timetable, fee balance and notices, restrict permissions.
  - Owner timetable, teacher timetable with permission, announcements,
    private student notifications, opt-in reminders, manual fee reminder.
  - Verify second institute and revoked accounts have no access.
  - Check archive repair and owner-only backup/recovery on dummy data.
  - Turn internet off and check local owner features preserve queued changes;
    new remote ERP features require internet. Check sync on reconnection.
  - Wait >15 minutes, try again; Render may take ~1 minute to wake.
    The app's timeout is increased to at least 150s. No silent automatic
    retry of mutations; refresh and retry existing forms as appropriate.

STEP 6 - AUTOMATIC REMINDERS AND ACCOUNT ARCHIVAL
------------------------------------------------
Render Web Services don't run Firebase Firestore event triggers or
Firebase Scheduler. This patch keeps the original Cloud trigger intact for
future Firebase usage. On Render, deleted/archived student access is
blocked by existing server checks immediately; use Student Accounts >
Check orphaned logins / repair for immediate Auth disable where needed.
The protected maintenance endpoint performs small, resumable orphan
repair pages and runs the bounded, idempotent fee-reminder queue. It needs
an external scheduler. There is NO scheduled execution just from deploy.

Optional template tools/erp-maintenance.yml.template: after staging test,
install as .github/workflows/erp-maintenance.yml on GitHub DEFAULT branch.
Do not merge unfinished ERP code into master simply to install it.
Set GitHub repository Actions secrets ERP_RENDER_URL and
ERP_MAINTENANCE_TOKEN (same hosted server token; no Firebase key in GitHub).
Use Actions > EduManage ERP maintenance > Run workflow to check first.
The template requests job runs hourly 09:00-20:00 IST. GitHub Actions
scheduled runs can be delayed or disabled, and allowance depends on your
account/repo. Review costs and run history. No uptime guarantee.
Student notices are in-app, not paid SMS/WhatsApp or push.
For real-time archival, reliable scheduling and larger usage, migrate to
a paid reliable host/Cloud Functions when budget permits.

STEP 7 - LIVE PROJECT (ONLY AFTER STAGING REVIEW)
-------------------------------------------------
Do not enable access to edu-manage-9679c until staging, dependency audit,
Firebase security rules and indexes, old-client compatibility, backup,
tenant isolation and real device tests have been reviewed. Separate
backend service for live environment recommended. Exact live Firebase
project ID, matching dedicated service account, and explicit
ERP_ALLOW_LIVE_FIREBASE=true would be required; never mix staging key
with live app. Review rules differences before deploying to live. Until
then distribute only dummy-data staging APK to consenting testers.

KNOWN LIMITS
------------
- Render Free may sleep after inactivity, suspend on quota/external
  traffic, restart at any time, and is not guaranteed production hosting.
- Database stays on Firebase Spark; plan quotas still apply. No data
  migration; Render stores no application records on ephemeral disk.
- Pilot controls (body size, concurrency, in-memory rate checking) not
  full production abuse prevention; rate buckets reset on restart.
- Optional App Check is not enabled by default; configure/test before
  wider launch. Dedicated service account keys need careful protection
  and rotation. Dependency audit remains mandatory.
- 40 pure JS tests and JS syntax checks passed in patch workspace.
  This environment does not have Flutter, Firebase emulators, or installed
  Firebase npm dependencies. Full Render/Firebase/Flutter tests and
  deployment have not been performed. The Windows script was checked
  against the known source patterns but not executed in PowerShell.
