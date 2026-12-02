# Starts trame entirely locally: the Firebase emulator suite (Firestore +
# Storage) as the permanent datastore, with its data persisted to
# .\emulator-data across restarts, plus the Node server itself. No real
# Firebase/GCP project is used anywhere -- see local-deploy/README.md for
# why (no card on file, anywhere, full stop).
#
# Meant to be run by Windows itself (Task Scheduler, "at log on") rather
# than typed by hand every time -- see README.md's "Auto-start" section
# for the one-time schtasks.exe commands that wire this up. Safe to run by
# hand too, for a manual start or to test changes to this script.

$ErrorActionPreference = "Stop"

# Resolve paths relative to this script's own location, not the caller's
# working directory -- Task Scheduler's starting directory is unreliable.
$RepoRoot = Split-Path -Parent $PSScriptRoot
$DataDir = Join-Path $RepoRoot "emulator-data"
$LogDir = Join-Path $RepoRoot "logs"
New-Item -ItemType Directory -Force -Path $DataDir, $LogDir | Out-Null

$EmulatorLog = Join-Path $LogDir "emulator.log"
$ServerLog = Join-Path $LogDir "server.log"

# Start-Process needs the actual resolved path, not the bare command name
# -- globally npm-installed CLIs like `firebase` are a .cmd/.ps1 shim on
# Windows, and Start-Process (unlike typing the name directly at a
# prompt) doesn't reliably apply PATHEXT resolution to find it.
$firebaseCmd = (Get-Command firebase -ErrorAction Stop).Source
$nodeCmd = (Get-Command node -ErrorAction Stop).Source

# --import brings back last run's data (first run: the folder doesn't
# exist yet, so firebase just starts empty, which is correct too).
# --export-on-exit writes it back out on a clean shutdown (Ctrl+C or a
# normal `Stop-Process`) -- this is this setup's equivalent of trame.db
# living on disk. It does NOT cover a hard crash or power loss between
# exports, which is exactly what backup-emulator-data.ps1's periodic
# snapshots are for -- the two are complementary, not redundant.
Write-Host "Starting Firebase emulators (Firestore + Storage)..."
$emulatorArgs = @(
  "emulators:start",
  "--only", "firestore,storage",
  "--project", "trame-dev",
  "--import", $DataDir,
  "--export-on-exit", $DataDir
)
$emulatorProc = Start-Process -FilePath $firebaseCmd -ArgumentList $emulatorArgs `
  -WorkingDirectory $RepoRoot -NoNewWindow -PassThru `
  -RedirectStandardOutput $EmulatorLog -RedirectStandardError "$EmulatorLog.err"

# Wait for both emulators to actually accept connections before starting
# the server -- server.js's first request would otherwise race their own
# startup (the Firestore one in particular, a JVM, takes a few seconds).
# A raw TCP check rather than an HTTP one -- what status code an
# unmapped path on either emulator returns isn't worth depending on.
function Wait-ForPort($port, $label) {
  Write-Host "Waiting for $label on port $port..."
  for ($i = 0; $i -lt 60; $i++) {
    if ((Test-NetConnection -ComputerName "127.0.0.1" -Port $port -InformationLevel Quiet -WarningAction SilentlyContinue)) {
      return $true
    }
    Start-Sleep -Seconds 1
  }
  return $false
}

if (-not (Wait-ForPort 8089 "the Firestore emulator")) {
  Write-Error "Firestore emulator didn't come up after 60s -- check $EmulatorLog"
  exit 1
}
if (-not (Wait-ForPort 9199 "the Storage emulator")) {
  Write-Error "Storage emulator didn't come up after 60s -- check $EmulatorLog"
  exit 1
}

Write-Host "Starting the Node server..."
$env:FIRESTORE_EMULATOR_HOST = "127.0.0.1:8089"
$env:FIREBASE_STORAGE_EMULATOR_HOST = "127.0.0.1:9199"
$env:GCLOUD_PROJECT = "trame-dev"
if (-not $env:PORT) { $env:PORT = "18090" }

$serverProc = Start-Process -FilePath $nodeCmd -ArgumentList "server.js" `
  -WorkingDirectory $RepoRoot -NoNewWindow -PassThru `
  -RedirectStandardOutput $ServerLog -RedirectStandardError "$ServerLog.err"

Write-Host "trame is up on port $($env:PORT) -- reachable over ZeroTier at this PC's ZeroTier IP."
Write-Host "Logs: $EmulatorLog / $ServerLog"

# Keep this script (and therefore the scheduled task that ran it) alive
# for as long as either process is -- if the server dies, bring the whole
# thing down cleanly so the emulator's --export-on-exit actually fires
# instead of leaving an orphaned emulator process with nothing watching it.
Wait-Process -Id $serverProc.Id, $emulatorProc.Id -Any
if (-not $emulatorProc.HasExited) { Stop-Process -Id $emulatorProc.Id }
if (-not $serverProc.HasExited) { Stop-Process -Id $serverProc.Id }
