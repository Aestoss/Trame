# Periodic safety snapshot of the running emulator's data, independent of
# start-trame.ps1's --export-on-exit. That flag only fires on a clean
# shutdown -- a crash, a power cut, or Windows Update rebooting the
# machine would lose everything since the last clean stop otherwise.
# This is the direct replacement for the old lib/backup.js (same
# interval/retention idea, different thing being backed up).
#
# Must run while start-trame.ps1's emulators are already up -- it asks
# the running emulator to export, it doesn't start one of its own.
# Meant to be run every 15 minutes by Task Scheduler -- see README.md.

$ErrorActionPreference = "Stop"

$RepoRoot = Split-Path -Parent $PSScriptRoot
$BackupRoot = Join-Path $RepoRoot "backups"
$MaxBackups = 12   # 12 x 15 min = 3 hours of history, same ballpark as the old lib/backup.js
New-Item -ItemType Directory -Force -Path $BackupRoot | Out-Null

$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$target = Join-Path $BackupRoot $stamp

# A native command's non-zero exit doesn't throw in PowerShell the way a
# cmdlet error does, $ErrorActionPreference or not -- check $LASTEXITCODE
# explicitly rather than wrapping this in a try/catch that would never
# actually trigger.
& firebase emulators:export $target --project trame-dev --force 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) {
  # The emulator not being up right now (PC just booted, or
  # start-trame.ps1 hasn't finished starting it yet) is the expected,
  # harmless case -- just skip this cycle rather than error out.
  Write-Host "Skipped: emulator export failed (exit $LASTEXITCODE), probably not running yet."
  exit 0
}

$existing = Get-ChildItem -Path $BackupRoot -Directory | Sort-Object Name -Descending
if ($existing.Count -gt $MaxBackups) {
  $existing | Select-Object -Skip $MaxBackups | ForEach-Object {
    Remove-Item -Recurse -Force $_.FullName
  }
}

Write-Host "Snapshot written to $target"
