# Health checks: healthy, secure, reachable

Commands that look at the laptop and say what needs attention. Ten only check and change nothing. Two, `pc-upgrade` and `pc-clean`, change the laptop, and only with `-Apply` in an administrator window. Run them from any folder, in any window (cmd, PowerShell 5.1 or 7), or over SSH.

| | |
| --- | --- |
| Config | `config/health/settings.json` (thresholds, and the lists of what is expected to listen, start and hold admin rights) |
| Admin | no; an administrator window adds the drift check and two Security lines |
| Needs | the repo's `bin` folder on your Path (below) |
| Spec, decisions | health checks spec; decisions 0012, 0013, 0021, 0022, 0023 |

## The commands

| Command | Answers | Admin |
| --- | --- | --- |
| `pc-health` | Everything below, with one summary line | best with |
| `pc-remote` | Can the laptop be reached, and will it stay reachable? Tailscale, sshd, RustDesk, Ubuntu, power, clock | no |
| `pc-security` | Is protection on, and has anything tripped it? Defender, firewall, Secure Boot, BitLocker, ASR events, failed sign-ins | partly |
| `pc-exposure` | Is anything listening, starting or holding admin rights that the repo doesn't list? | no |
| `pc-updates` | What is waiting: Windows, apps (winget), Ubuntu packages; is a restart due? | no |
| `pc-events` | What went wrong in the last 7 days: blue screens, disk and hardware errors, failed services, crashes | no |
| `pc-disk` | Is the disk healthy, how full is it, and where is the space going? | partly |
| `pc-perf` | Is the laptop under pressure right now (memory, processor), and is the battery worn? | partly |
| `pc-drift` | Does the laptop still match the repo? Same as `.\scripts\Invoke-Rebuild.ps1 -Step All`. In a normal window Firmware and Ssh show `[skipped]`: `sudo pc-drift` checks them too | yes |
| `pc-integrity` | Are Windows' own files intact (sfc, DISM), is the file system free of errors (chkdsk's online scan), and is the recovery environment enabled? 5 to 15 minutes; not part of `pc-health` | yes |

**These two change the laptop, with `-Apply` only.** Without it they list what they would do:

| Command | With `-Apply` (admin) |
| --- | --- |
| `pc-upgrade` | (Was `pc-update` until 2026-12-21, decision 0021.) Upgrades the apps (`winget upgrade --all`), updates Defender's signatures. Not Windows Update: `pc-updates` shows what it has waiting (decision 0023). Not the per-user apps (the terminal tools and Claude Code), which winget won't upgrade from an administrator window: `winget upgrade --all` in a normal window. Then run `pc-drift` |
| `pc-clean` | Deletes temp files older than 7 days, the Delivery Optimization cache, superseded Windows components, old vista-forge toolkit versions (Windows, and Ubuntu if it runs) and `vf-*` release-test folders untouched for 7 days. For good, not to the Recycle Bin |

Each line is one of:

| Line | Means |
| --- | --- |
| `[ok]` | As it should be |
| `[warn]` | Look at it; often routine (updates waiting) |
| `[failed]` | Fix it. The command's exit code is 1 |
| `[change]` | From `pc-drift`: the laptop differs from the repo; re-apply that step ([README](README.md#how-to-run-a-step)). From `pc-upgrade` and `pc-clean`: what `-Apply` would do |
| `[info]` | For your eyes; not judged |
| `[skipped]` | Needs administrator (the line names the command: put `sudo` in front), or Ubuntu isn't running |

What each command checks, exactly, is at the top of its script in `scripts/health/`.

## Set up (once, by hand)

Put the repo's `bin` folder on your user Path. No admin needed; open a new window afterwards.

```powershell
$bin = "$HOME\git\rafael5\win-laptop\bin"
$path = [Environment]::GetEnvironmentVariable('Path', 'User')
if (($path -split ';') -notcontains $bin) { [Environment]::SetEnvironmentVariable('Path', ($path.TrimEnd(';') + ';' + $bin), 'User') }
```

To undo: Settings > System > About > Advanced system settings > Environment Variables, and take the entry out of the user Path.

## Routine

| When | Run |
| --- | --- |
| Weekly | `sudo pc-health` |
| Something feels off, or from another machine | `pc-remote`, or `ssh dell-win11 pc-health` from minty (an SSH session is an administrator session, so this is the whole check, drift included: 4 minutes 23 seconds on 2026-12-22) |
| Monthly | `sudo pc-upgrade -Apply`, then `winget upgrade --all` (normal window: the per-user apps; then open a new SSH session, `ssh.md`, section 5); `pc-updates`, then Windows and Dell updates (`updates.md`); `pc-integrity`; `pc-clean` if `pc-disk` shows space worth having back |
| After a Windows feature update | `pc-drift`, then re-apply steps that show `[change]` |
| After installing or removing an app | `pc-exposure`, and bring its lists up to date (below) |

## What to do about a line

| Line from | Do |
| --- | --- |
| `pc-remote` | Tailscale and RustDesk: `remote-access.md`. sshd: `ssh.md`. Ubuntu not running: sign in once, or start the task `Start Ubuntu` (`wsl-vista.md`). Power: `pc-drift`, then step Harden |
| `pc-remote`, clock off | Settings > Time & language > Date & time > **Sync now**. Windows syncs by itself about weekly (task `SynchronizeTime`); a clock that keeps drifting points at the CMOS battery |
| `pc-security`, Defender or firewall off | Windows Security shows what turned it off; then `pc-drift` and step Harden (`hardening.md`) |
| `pc-security`, ASR lines | `hardening.md`, "Review the ASR audit log". One `svchost.exe -> lsass.exe` block per boot is normal |
| `pc-security`, failed sign-ins above the limit | Only tailnet devices can reach SSH: find which one (`Get-WinEvent -LogName OpenSSH/Operational`), and check the Tailscale access rules (`remote-access.md`) |
| `pc-exposure`, something not expected | Next section |
| `pc-updates` | `updates.md` |
| `pc-disk`, low on space | `pc-clean`, then `pc-clean -Apply`. The `[info]` lines show what else is large; Downloads, the Recycle Bin and `Windows.old` are yours to clear |
| `pc-disk`, drive not healthy, errors, or wear above the limit | Make sure the backup is current (backup and restore spec) before anything else; the drive is on its way out |
| `pc-disk`, Ubuntu's disk file much larger than its contents | "Compact Ubuntu's disk file" below |
| `pc-perf`, memory or processor | The `[info]` lines name the programs. `vmmemWSL` is Ubuntu: its limit is `config/wsl/.wslconfig` (`wsl-vista.md`) |
| `pc-perf`, battery below the limit | The laptop lives on AC power, so a worn battery only matters in a power cut or on the road. Replace it, or lower `batteryMinPercent` on purpose |
| `pc-integrity`, `[failed]` | In an admin window, in this order: `DISM /Online /Cleanup-Image /RestoreHealth`, then `sfc /scannow`, restart, `pc-integrity` again. From a normal window DISM needs this form: `sudo powershell -NoProfile -Command "DISM /Online /Cleanup-Image /RestoreHealth | Out-Host"` (Lessons, 2026-12-21) |
| `pc-integrity`, file system has errors | Make sure the backup is current, then in an admin window `Repair-Volume -DriveLetter C -SpotFix` (fixes what the scan logged, in seconds); if it still fails, `chkdsk C: /f` and restart (the laptop is unreachable while it runs). Then `pc-disk`: errors that come back mean the drive is failing |
| `pc-integrity`, recovery environment not enabled | In an admin window `reagentc /enable`, then `pc-integrity` again. A Windows feature update can leave it off |
| `pc-events`, `[failed]` | Blue screen, disk or hardware error: read the events (command at the top of `scripts/health/Events.ps1`), run step Firmware for Dell updates, and make sure the backup is current (backup and restore spec) |
| `pc-drift`, `[change]` | Re-apply that step |

## When pc-exposure reports something not expected

1. Work out what it is. A program you just installed adding a service, a startup entry or a task is normal.
2. **You want it:** add an entry to the right list in `config/health/settings.json` with a `what` that says what it is; run `pc-exposure` again; commit.
3. **You don't want it:** remove it (uninstall the app, or turn the entry off in Task Manager > Startup apps), then run `pc-exposure` again.
4. **You can't explain it,** above all a new administrator, user account or listening program: treat it as a possible break-in. Disconnect from the network, run a Defender full scan (`Start-MpScan -ScanType FullScan`), and change the passwords this laptop holds from another device.

`match` is a wildcard pattern (`*`, `?`, `[0-9]`). Keep patterns narrow: a test refuses a pattern that matches everything.

## Compact Ubuntu's disk file (by hand, rarely)

The file only grows. When `pc-disk` warns, in an admin window (Ubuntu and VistA stop for a few minutes):

```powershell
Get-ChildItem $env:LOCALAPPDATA\wsl -Recurse -Filter ext4.vhdx | Select-Object FullName   # the file's path
wsl --shutdown
diskpart
```

In diskpart: `select vdisk file="<path>"`, `compact vdisk`, `exit`. Then start Ubuntu again: run the task `Start Ubuntu`, or sign out and in.

## Change a threshold

Edit the number in `config/health/settings.json`, run the command, commit. The names: `eventDays` (how far back the logs are read), `signatureMaxAgeDays`, `quickScanMaxAgeDays`, `updateMaxAgeDays`, `failedSignInsWarn`, `appCrashesWarn`, `stabilityMin`, `tailscaleKeyWarnDays`, `clockOffsetWarnSeconds`, `diskFreeWarnPercent`, `diskFreeFailPercent`, `ssdWearWarnPercent`, `ssdTempWarnC`, `wslSlackWarnGB`, `uptimeWarnDays`, `memoryWarnPercent`, `cpuWarnPercent`, `batteryMinPercent`, `bootWarnSeconds`, `cleanTempDays`.

## Watch out

- In a normal window `pc-health` skips the drift check, the TPM line, Windows sign-in failures, the drive's wear and temperature, and the start-up time. The weekly run is `sudo pc-health`.
- `pc-clean -Apply` deletes for good. Look at its check first; it never touches the Recycle Bin, Downloads or `Windows.old`. In your home folder it deletes only `vf-*` folders untouched for `cleanTempDays` days (rename one to keep it), and in Ubuntu only old toolkit versions (decision 0022).
- `pc-upgrade -Apply` over SSH or RustDesk: when Tailscale itself is upgraded the connection drops for a moment and comes back.
- `pc-updates` asks Microsoft and winget, so it takes about half a minute and needs the network.
- Ubuntu is only looked into when it already runs; the checks never start it.
- `pc-exposure` sees the ordinary ways software adds itself. It does not look inside `\Microsoft\` tasks, Windows' own services or drivers (see the top of `scripts/health/Exposure.ps1`).

## Lessons (2026-12-14, first run)

- The lid setting is hidden from `powercfg /query`; `/qh` shows it.
- In ASR events, `Path` is the program that was stopped and `Process Name` what it reached for.- The battery held 39% of its design capacity (15,914 of 41,165 mWh) on the first `pc-perf` run: it warns until the battery is replaced or the limit changed.
- `sfc` writes UTF-16; `pc-integrity` strips the NUL characters before reading its verdict.
- The first week's logs still hold the install's noise (services failing to start on 2026-12-12 and 13, a shadow copy limit, Store installs retried): the service-failure warning clears once those are older than `eventDays`.

## Lessons (2026-12-20)

- Three checks added: the clock (`pc-remote`), and the file system scan and the recovery environment (`pc-integrity`). The scan went into `pc-integrity`, not `pc-disk`, because it takes minutes and needs administrator, and `pc-disk` runs in the weekly `pc-health`.
- The Windows Time service is stopped most of the time (start type Manual; a weekly task starts it), so `w32tm /query /status` fails. `w32tm /stripchart` asks a time server directly and needs neither the service nor administrator.
- `reagentc /info` needs administrator.

## Lessons (2026-12-21)

- The first admin run of `pc-integrity` found one damaged file in the component store (the 32-bit `Windows.UI.Xaml.dll`; sfc found the files in use intact). `DISM /Online /Cleanup-Image /RestoreHealth` is the repair.
- `sudo DISM ...` typed directly fails at once with "Error: 31, An error occurred while creating the log file". DISM works under `sudo` when PowerShell passes its output on: `sudo powershell -NoProfile -Command "DISM /Online /Cleanup-Image /RestoreHealth | Out-Host"`. `pc-integrity` already runs DISM that way, so `sudo pc-integrity` is fine.
- `pc-clean` took on the toolkit's leftovers (decision 0022).
- `pc-security` puts each ASR rule's events on one line (count, rule ID and name, programs, what they reached for, folders and the latest one). Before, every toolkit version unpacked into a new folder added its own lines. The query in `hardening.md`, "Review the ASR audit log", still lists them one by one.
- `pc-exposure` warned about Firefox's maintenance service, its two scheduled tasks (background update, default browser agent) and its sign-in entry (Firefox's setting "Open Firefox automatically when your computer starts up"), all there since Firefox moved to winget's `Mozilla.Firefox` on 2026-12-20 (`apps.md`). Added to the expected lists in `config/health/settings.json`.
- No `pc-` command fails for want of administrator. Each either runs in a normal window and marks what it could not see `[skipped]`, naming the `sudo` command that shows it; or, when all of it needs administrator (`pc-integrity`, and `-Apply` of `pc-clean` and `pc-upgrade`), does nothing and prints one line, `Not run: ... Run it with sudo in front: sudo pc-...`, with exit code 1. Before this those three stopped with a PowerShell error.
