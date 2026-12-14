# Health checks spec

Dec 14, 2026 (decision 0012)

Read-only commands that report whether the laptop is healthy, secure and reachable. They complement the rebuild steps: a step's check says whether the laptop matches the repo (settings); a health check says how the laptop is doing (state: is Defender running, did a disk log errors, is something new listening). Runbook: `docs/runbooks/health.md`.

## Layout

| File | Role |
| --- | --- |
| `bin/pc-*.cmd` | One line each: runs its script in Windows PowerShell 5.1 with the execution policy bypassed for that run. `bin` is on the user Path, so the commands work from any folder, in cmd, PowerShell 5.1 and 7, and over SSH |
| `scripts/health/<Name>.ps1` | One check each. Its header says what it checks |
| `scripts/health/Health.ps1` | Runs all of them, then the drift check when run as administrator; prints a summary |
| `config/health/settings.json` | Thresholds and expected lists |
| `scripts/modules/Rebuild.psm1` | Shared helpers: `Write-RbCheck`, `Get-RbFailedCount`, `Get-RbUnexpected`, `Get-RbEvents`, `Get-RbHealthSettings` |

## How every check behaves

- Changes nothing, ever: there is no `-Apply`. Fixes go through the rebuild steps and runbooks.
- Never elevates. A line that needs administrator prints `[skipped]` in a normal window.
- Lines: `[ok]`, `[warn]`, `[failed]`, `[info]`, `[skipped]`; the drift check adds the steps' own `[change]`. The text of a line says what healthy looks like; a line that is not ok adds `(now: ...)`.
- Exit code 1 if any line is `[failed]`, otherwise 0. `[warn]` never fails a command.
- Never starts Ubuntu: Ubuntu is only asked when it already runs.

## Commands

| Command | Script | Checks |
| --- | --- | --- |
| `pc-health` | `Health.ps1` | Remote, Security, Exposure, Updates, Events; then `Invoke-Rebuild.ps1 -Step All` as administrator. Summary: failed, warn, drifted, skipped, ok |
| `pc-remote` | `Remote.ps1` | Tailscale running and online, no health warnings, key expiry more than `tailscaleKeyWarnDays` away (warn); services Tailscale, sshd, RustDesk running and automatic; ports 22 and 21118 listening; task `Start Ubuntu`; Ubuntu running and its `ssh` unit active; on AC power (warn); the active power plan on AC: never sleeps, lid does nothing |
| `pc-security` | `Security.ps1` | Defender: antivirus, real-time, behaviour and download protection, Tamper Protection, signature age; quick scan age and detections (warn). Firewall on for three profiles; networks other than Tailscale Public (warn). Secure Boot; BitLocker on C: (warn); TPM (admin). ASR events 1121 and 1122 grouped (info). Failed sign-ins: SSH log, and Security log 4625 as admin (warn above `failedSignInsWarn`) |
| `pc-exposure` | `Exposure.ps1` | Against the expected lists: Administrators members and enabled users (failed); TCP listeners off loopback as `port process`; Run keys and Startup folders as `Run: name` and `Startup: file`; scheduled tasks outside `\Microsoft\`; services not disabled whose program is outside the Windows folder (all warn) |
| `pc-updates` | `Updates.ps1` | Restart pending (warn); newest hotfix at most `updateMaxAgeDays` old (failed); updates Windows Update offers, `winget upgrade` rows and `apt list --upgradable` count (warn, listed as info) |
| `pc-events` | `Events.ps1` | In the last `eventDays`: blue screens, disk and file system errors, uncorrected WHEA errors (failed); corrected WHEA errors, Kernel-Power 41, Service Control Manager failures, program crashes and hangs above `appCrashesWarn`, reliability index below `stabilityMin` (warn); top five other sources of System log errors (info) |
| `pc-drift` | `Invoke-Rebuild.ps1 -Step All` | Every rebuild step's check (rebuild module spec). Administrator |

## Left out on purpose

- **Fixing anything.** A check that also repairs hides what happened. Installing updates and cleaning up stay in `updates.md`.
- **A scheduled run and notifications.** Run by hand, or from minty over SSH; add a task only if the weekly run keeps being forgotten.
- **Dell's update scan** outside the drift check: it needs administrator and step Firmware already does it.
- **Tasks under `\Microsoft\`, Windows' own services, drivers, startup command lines** in `pc-exposure`: hundreds of entries that Windows and driver updates change, so the list would need constant upkeep.
- **Disk space, SSD wear, performance, system file integrity, clean-up:** proposed as a second set (`pc-disk`, `pc-perf`, `pc-integrity`, `pc-update`, `pc-clean`); to be added if the first set proves useful.
