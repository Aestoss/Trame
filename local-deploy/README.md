# Running trame fully locally, with no cloud account at all

## Why this exists

Every cloud path considered for this migration -- Cloud Run, a GCP Compute
Engine VM, an Oracle Cloud VM -- turned out to require a payment card on
file, even to use their "Always Free" tiers at zero actual cost. That's a
hard no: no card goes on file anywhere, for any service, especially not
one with a metered API behind it.

The way out: the Firestore/Cloud Storage rework this app already went
through was built and verified entirely against the **Firebase Local
Emulator Suite** -- a real, local implementation of Firestore and Cloud
Storage, with no cloud project involved. Nothing about that changes here;
this just makes the emulator the *permanent* datastore (instead of
something only used for testing), running on your own PC, accessible from
your phone over the ZeroTier network you already have between them. No
Firebase project, no GCP project, no card, anywhere.

The tradeoff, honestly: your PC has to be on and signed in for trame to be
reachable, and you own backups of your own save data instead of a cloud
provider managing durability for you (`backup-emulator-data.ps1`, below,
is that backup).

## One-time setup (on the Windows PC)

1. **Node.js 22+** -- [nodejs.org](https://nodejs.org), the LTS installer.
2. **The Firebase CLI**: `npm install -g firebase-tools`
3. **Git**, if not already installed -- [git-scm.com](https://git-scm.com).
4. **Clone the repo** somewhere permanent, e.g. `C:\trame`:
   ```
   git clone https://github.com/Aestoss/trame C:\trame
   cd C:\trame
   npm install
   ```
5. **Confirm ZeroTier is running** on this PC and that your phone is on
   the same ZeroTier network -- nothing to change here, just double-check
   before relying on it.

## Starting it by hand (to test before automating)

```powershell
cd C:\trame
.\local-deploy\start-trame.ps1
```

This starts the Firestore + Storage emulators (with their data persisted
to `C:\trame\emulator-data`, created on first run) and then `server.js`,
and waits on both. `Ctrl+C` stops it cleanly, which also triggers the
emulator's own export -- check `C:\trame\logs\` if anything looks wrong.

Once it's up, confirm from your phone (over ZeroTier) that
`http://<this PC's ZeroTier IP>:18090` loads. If you want it on a
different port, set `$env:PORT` before running the script, or add it to
the scheduled task's command line in the next section.

## Auto-start at log on

Run whether this PC auto-logs-in or you sign in manually -- either way,
trame comes up without you having to remember to start it. Run once, in
an **elevated** PowerShell prompt (right-click -> Run as administrator),
adjusting the path if you cloned somewhere other than `C:\trame`:

```powershell
schtasks /create /tn "Trame Server" /sc onlogon /rl highest /f `
  /tr "powershell.exe -ExecutionPolicy Bypass -File C:\trame\local-deploy\start-trame.ps1"

schtasks /create /tn "Trame Backup" /sc minute /mo 15 /rl highest /f `
  /tr "powershell.exe -ExecutionPolicy Bypass -File C:\trame\local-deploy\backup-emulator-data.ps1"
```

Why `onlogon` and not `onstart` (boot): a task that runs as SYSTEM at
boot often can't find `node`/`firebase` on PATH the way your own user
account can, since those were installed per-user. `onlogon` runs as you,
right when you sign in, which sidesteps that entirely -- if this PC signs
you in automatically after boot, it's effectively the same as "at boot"
anyway.

To undo: `schtasks /delete /tn "Trame Server" /f` (and the same for
`"Trame Backup"`).

## Backups

`backup-emulator-data.ps1` asks the *already-running* emulator for a full
export every 15 minutes, into timestamped folders under
`C:\trame\backups\`, keeping the last 12 (3 hours of history) and pruning
older ones automatically. `start-trame.ps1`'s own `--export-on-exit` only
covers a clean stop -- this covers a crash, a forced reboot, or Windows
Update, which a clean-exit-only export would miss entirely.

For anything you'd actually hate to lose, copy `C:\trame\backups\<latest>`
somewhere off this PC occasionally (an external drive, a personal Google
Drive/Dropbox folder) -- this is also the easiest path if a cheap or free
cloud option becomes worth revisiting later: that folder is exactly what
`--import` on a real Firestore project would need.

## If this PC ever needs to change

Everything that matters is `C:\trame\emulator-data\` (live) and
`C:\trame\backups\` (history) -- copy either to a new machine, point
`start-trame.ps1` at it, and it picks up right where it left off.
