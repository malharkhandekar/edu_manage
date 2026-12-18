$ErrorActionPreference = 'Stop'
Set-Location (Split-Path -Parent $PSScriptRoot)
$paths = @(
  'lib/services/teacher_account_service.dart',
  'lib/services/teacher_portal_service.dart',
  'lib/services/student_account_service.dart',
  'lib/services/erp_day5_service.dart',
  'lib/screens/teacher/teacher_password_gate.dart',
  'lib/screens/backup/backup_screen.dart'
)
$utf8 = New-Object System.Text.UTF8Encoding($false)
$pending = @{}
foreach ($path in $paths) {
    if (!(Test-Path -LiteralPath $path)) { throw "Missing $path. Install Day 3-6 updates first." }
    $src = [System.IO.File]::ReadAllText((Resolve-Path -LiteralPath $path).Path)
    if ($src.Contains('ErpTransport.callable(')) { continue }
    if ($src -notmatch '_functions\s*\.\s*httpsCallable\s*\(') { throw "Unexpected code in $path; stop and share this file." }
    $src = [regex]::Replace($src, '_functions\s*\.\s*httpsCallable\s*\(', 'ErpTransport.callable(')
    $src = [regex]::Replace($src, "(?m)^\s*final\s+_functions\s*=\s*FirebaseFunctions\.instanceFor\(region:\s*'asia-south1'\);\r?\n", "")
    if ($src -match '\b_functions\b') { throw "Other Functions usage in $path; review needed." }
    $src = "import 'package:edu_manage/services/erp_transport.dart';" + [Environment]::NewLine + $src
    $pending[$path] = $src
}
# Verify all changes before writing, so unexpected newer files do not cause
# a partially applied patch.
foreach ($file in (Get-ChildItem lib -Recurse -File -Filter '*.dart')) {
    $rel = $file.FullName.Substring((Get-Location).Path.Length+1).Replace('\','/')
    if ($rel -eq 'lib/services/erp_transport.dart') { continue }
    $src = if ($pending.ContainsKey($rel)) { $pending[$rel] } else { [System.IO.File]::ReadAllText($file.FullName) }
    if ($src -match '\.\s*httpsCallable(?:FromUrl|FromUri)?\s*\(') { throw "Unmigrated callable in $rel; share this file before continuing." }
}
foreach ($path in $pending.Keys) {
    [System.IO.File]::WriteAllText((Resolve-Path -LiteralPath $path).Path, $pending[$path], $utf8)
    Write-Host "Updated $path"
}
Write-Host "All ERP callable routes are connected to ErpTransport."
