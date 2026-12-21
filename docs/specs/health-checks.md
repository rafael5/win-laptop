# Health checks spec

Dec 14, 2026 - revised Dec 21, 2026 (decisions 0012, 0013, 0021, 0022, 0023)

Commands that report whether the laptop is healthy, secure and reachable: ten read-only checks, and two maintenance commands that change it with `-Apply`. They complement the rebuild steps: a step's check says whether the laptop matches the repo (settings); a health check says how the laptop is doing (state: is Defender running, did a disk log errors, is something new listening). Runbook: `docs/runbooks/health.md`.

## Layout

| File | Role |
| --- | --- |
| `bin/pc-*.cmd` | One line each: runs its script in Windows PowerShell 5.1 with the execution policy bypassed for that run. `bin` is on the user Path, so the commands work from any folder, in cmd, PowerShell 5.1 and 7, and over SSH |
| `scripts/health/<Name>.ps1` | One command each. Its header says what it checks; `Upgrade.ps1` and `Clean.ps1` also what `-Apply` changes |
| `scripts/health/Health.ps1` | Runs all of them, then the drift check when run as administrator; prints a summary |
| `config/health/settings.json` | Thresholds and expected lists |
| `scripts/modules/Rebuild.psm1` | Shared helpers: `Write-RbCheck`, `Get-RbFailedCount`, `Get-RbUnexpected`, `Get-RbEvents`, `Get-RbHealthSettings`, `Test-RbDistroRunning`, `ConvertFrom-RbWingetUpgrade`, `Get-RbWingetUpgrades`, `Get-RbOldFiles`, `Get-RbFolderMB`, `Remove-RbOldFiles` |

## How every check behaves

- Changes nothing, ever: a check has no `-Apply` (a test enforces it). Fixes go through the rebuild steps, the runbooks, or the two maintenance commands below.
- Never elevates, and never fails for want of administrator. A line that needs it prints `[skipped]` in a normal window and names the `sudo` command that shows it. A command that needs it for everything (`pc-integrity`; `-Apply` of `pc-clean` and `pc-upgrade`) does nothing there: it prints one line, `Not run: ... Run it with sudo in front: sudo pc-...`, and exits with code 1.
- Lines: `[ok]`, `[warn]`, `[failed]`, `[info]`, `[skipped]`; the drift check adds the steps' own `[change]`. The text of a line says what healthy looks like; a line that is not ok adds `(now: ...)`.
- Exit code 1 if any line is `[failed]`, otherwise 0. `[warn]` never fails a command.
- Never starts Ubuntu: Ubuntu is only asked when it already runs.

## Commands

| Command | Script | Checks |
| --- | --- | --- |
| `pc-health` | `Health.ps1` | Remote, Security, Exposure, Updates, Events, Disk, Perf; then `Invoke-Rebuild.ps1 -Step All` as administrator. Summary: failed, warn, drifted, skipped, ok |
| `pc-remote` | `Remote.ps1` | Tailscale running and online, no health warnings, key expiry more than `tailscaleKeyWarnDays` away (warn); services Tailscale, sshd, RustDesk running and automatic; ports 22 and 21118 listening; task `Start Ubuntu`; Ubuntu running and its `ssh` unit active; on AC power (warn); the active power plan on AC: never sleeps, lid does nothing; clock more than `clockOffsetWarnSeconds` from `time.windows.com` (one `w32tm /stripchart` sample; warn, skipped without an answer) |
| `pc-security` | `Security.ps1` | Defender: antivirus, real-time, behaviour and download protection, Tamper Protection, signature age; quick scan age and detections (warn). Firewall on for three profiles; networks other than Tailscale Public (warn). Secure Boot; BitLocker on C: (warn); TPM (admin). ASR events 1121 and 1122, one line per rule and outcome: count, rule (ID and name from the hardening settings), programs, what they reached for, folders and the latest one (info). Failed sign-ins: SSH log, and Security log 4625 as admin (warn above `failedSignInsWarn`) |
| `pc-exposure` | `Exposure.ps1` | Against the expected lists: Administrators members and enabled users (failed); TCP listeners off loopback as `port process`; Run keys and Startup folders as `Run: name` and `Startup: file`; scheduled tasks outside `\Microsoft\`; services not disabled whose program is outside the Windows folder (all warn) |
| `pc-updates` | `Updates.ps1` | Restart pending (warn); newest hotfix at most `updateMaxAgeDays` old (failed); updates Windows Update offers, `winget upgrade` rows and `apt list --upgradable` count (warn, listed as info) |
| `pc-events` | `Events.ps1` | In the last `eventDays`: blue screens, disk and file system errors, uncorrected WHEA errors (failed); corrected WHEA errors, Kernel-Power 41, Service Control Manager failures, program crashes and hangs above `appCrashesWarn`, reliability index below `stabilityMin` (warn); top five other sources of System log errors (info) |
| `pc-disk` | `Disk.ps1` | Per fixed volume: healthy (failed); free space below `diskFreeWarnPercent` (warn) or `diskFreeFailPercent` (failed); dirty mark (admin, warn). Per drive: healthy (failed); as admin wear above `ssdWearWarnPercent` and temperature above `ssdTempWarnC` (warn), uncorrected errors (failed). TRIM on (warn). Ubuntu's disk file against `df` inside, more than `wslSlackWarnGB` apart (warn). Sizes of temp folders, Windows Update downloads, `Windows.old`, Downloads (info) |
| `pc-perf` | `Perf.ps1` | All warn: uptime above `uptimeWarnDays`; memory in use and committed memory above `memoryWarnPercent`; processor above `cpuWarnPercent` over three one-second samples; battery full charge below `batteryMinPercent` of design (`powercfg /batteryreport`); as admin the last start-up above `bootWarnSeconds` (Diagnostics-Performance event 100). Top five programs by memory and by processor (info) |
| `pc-integrity` | `Integrity.ps1` | `reagentc /info`: recovery environment enabled (warn). `Repair-Volume -Scan` on the system drive (chkdsk's online scan, looks only): errors are failed. `sfc /verifyonly` and `DISM /Online /Cleanup-Image /ScanHealth`: damage is failed. A scan that could not finish is warn. Administrator; not part of `pc-health` |
| `pc-drift` | `Invoke-Rebuild.ps1 -Step All` | Every rebuild step's check (rebuild module spec). Administrator; in a normal window Firmware and Ssh are `[skipped]` and the rest are checked |

## Maintenance commands (decision 0013)

Built like a rebuild step: without `-Apply` nothing changes and each line is `[ok]`, `[change]` (what `-Apply` would do), `[by hand]` or `[skipped]`; `-Apply` needs administrator. `pc-health` never runs them.

| Command | Script | Checks, and with -Apply does |
| --- | --- | --- |
| `pc-upgrade` | `Upgrade.ps1` | Lists what winget would upgrade and whether Defender's signatures are from today. Apply: `winget upgrade --all --source winget` with agreements accepted (pinned apps skipped, decision 0019), `Update-MpSignature`. Not Windows Update (decision 0023), Dell firmware, Ubuntu or RustDesk |
| `pc-clean` | `Clean.ps1` | Lists MB in files older than `cleanTempDays` in the user's temp folder and, as admin, Windows' temp folder; the Delivery Optimization cache; whether DISM recommends a component cleanup. Apply: deletes those files (`Remove-RbOldFiles`: files in use are left, links are never followed, folders stay), `Delete-DeliveryOptimizationCache`, `DISM /Online /Cleanup-Image /StartComponentCleanup` without `/ResetBase`. Refuses to run if `TEMP` is not `%LOCALAPPDATA%\Temp`. Also (decision 0022) lists and, with apply, deletes: the numbered folders under `%LOCALAPPDATA%\vista-forge-toolkit` other than the one on the user Path (skipped unless the Path names exactly one installed version); in Ubuntu, only if it runs, those under `~/vista-forge-toolkit` other than the one `current` points to; folders named `vf-*` in the home folder whose folder and every file were last written at least `cleanTempDays` days ago. Links are never deleted or followed |

## Left out on purpose

- **Fixing anything from a check.** A check that also repairs hides what happened. The two maintenance commands are separate, say what they will do first, and repair nothing: a failed integrity check is repaired by hand (`health.md`).
- **A scheduled run and notifications.** Run by hand, or from minty over SSH; add a task only if the weekly run keeps being forgotten.
- **Dell's update scan** outside the drift check: it needs administrator and step Firmware already does it.
- **Tasks under `\Microsoft\`, Windows' own services, drivers, startup command lines** in `pc-exposure`: hundreds of entries that Windows and driver updates change, so the list would need constant upkeep.
- **In `pc-clean`:** the Recycle Bin, Downloads, `Windows.old`, browser caches, and anything in the home folder or Ubuntu beyond the toolkit's leftovers named above: a person decides those.
- **In `pc-upgrade`:** Windows Update itself (no supported command line), Dell firmware (step Firmware) and Ubuntu's packages (VistA runs there).
