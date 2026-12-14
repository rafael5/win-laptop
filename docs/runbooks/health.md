# Health checks: healthy, secure, reachable

Commands that look at the laptop and say what needs attention. They only check: none of them changes anything. Run them from any folder, in any window (cmd, PowerShell 5.1 or 7), or over SSH.

| | |
| --- | --- |
| Config | `config/health/settings.json` (thresholds, and the lists of what is expected to listen, start and hold admin rights) |
| Admin | no; an administrator window adds the drift check and two Security lines |
| Needs | the repo's `bin` folder on your Path (below) |
| Spec, decisions | health checks spec; decision 0012 |

## The commands

| Command | Answers | Admin |
| --- | --- | --- |
| `pc-health` | Everything below, with one summary line | best with |
| `pc-remote` | Can the laptop be reached, and will it stay reachable? Tailscale, sshd, RustDesk, Ubuntu, power | no |
| `pc-security` | Is protection on, and has anything tripped it? Defender, firewall, Secure Boot, BitLocker, ASR events, failed sign-ins | partly |
| `pc-exposure` | Is anything listening, starting or holding admin rights that the repo doesn't list? | no |
| `pc-updates` | What is waiting: Windows, apps (winget), Ubuntu packages; is a restart due? | no |
| `pc-events` | What went wrong in the last 7 days: blue screens, disk and hardware errors, failed services, crashes | no |
| `pc-drift` | Does the laptop still match the repo? Same as `.\scripts\Invoke-Rebuild.ps1 -Step All` | yes |

Each line is one of:

| Line | Means |
| --- | --- |
| `[ok]` | As it should be |
| `[warn]` | Look at it; often routine (updates waiting) |
| `[failed]` | Fix it. The command's exit code is 1 |
| `[change]` | Drift: the laptop differs from the repo. Re-apply that step ([README](README.md#how-to-run-a-step)) |
| `[info]` | For your eyes; not judged |
| `[skipped]` | Needs an administrator window, or Ubuntu isn't running |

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
| Weekly, in an admin window | `pc-health` |
| Something feels off, or from another machine | `pc-remote`, or `ssh dell-win11 pc-health` from minty (not elevated: the drift check is skipped) |
| After a Windows feature update | `pc-drift`, then re-apply steps that show `[change]` |
| After installing or removing an app | `pc-exposure`, and bring its lists up to date (below) |

## What to do about a line

| Line from | Do |
| --- | --- |
| `pc-remote` | Tailscale and RustDesk: `remote-access.md`. sshd: `ssh.md`. Ubuntu not running: sign in once, or start the task `Start Ubuntu` (`wsl-vista.md`). Power: `pc-drift`, then step Harden |
| `pc-security`, Defender or firewall off | Windows Security shows what turned it off; then `pc-drift` and step Harden (`hardening.md`) |
| `pc-security`, ASR lines | `hardening.md`, "Review the ASR audit log". One `svchost.exe -> lsass.exe` block per boot is normal |
| `pc-security`, failed sign-ins above the limit | Only tailnet devices can reach SSH: find which one (`Get-WinEvent -LogName OpenSSH/Operational`), and check the Tailscale access rules (`remote-access.md`) |
| `pc-exposure`, something not expected | Next section |
| `pc-updates` | `updates.md` |
| `pc-events`, `[failed]` | Blue screen, disk or hardware error: read the events (command at the top of `scripts/health/Events.ps1`), run step Firmware for Dell updates, and make sure the backup is current (backup and restore spec) |
| `pc-drift`, `[change]` | Re-apply that step |

## When pc-exposure reports something not expected

1. Work out what it is. A program you just installed adding a service, a startup entry or a task is normal.
2. **You want it:** add an entry to the right list in `config/health/settings.json` with a `what` that says what it is; run `pc-exposure` again; commit.
3. **You don't want it:** remove it (uninstall the app, or turn the entry off in Task Manager > Startup apps), then run `pc-exposure` again.
4. **You can't explain it,** above all a new administrator, user account or listening program: treat it as a possible break-in. Disconnect from the network, run a Defender full scan (`Start-MpScan -ScanType FullScan`), and change the passwords this laptop holds from another device.

`match` is a wildcard pattern (`*`, `?`, `[0-9]`). Keep patterns narrow: a test refuses a pattern that matches everything.

## Change a threshold

Edit the number in `config/health/settings.json`, run the command, commit. The names: `eventDays` (how far back the logs are read), `signatureMaxAgeDays`, `quickScanMaxAgeDays`, `updateMaxAgeDays`, `failedSignInsWarn`, `appCrashesWarn`, `stabilityMin`, `tailscaleKeyWarnDays`.

## Watch out

- In a normal window `pc-health` skips the drift check, the TPM line and Windows sign-in failures. The weekly run belongs in an admin window.
- `pc-updates` asks Microsoft and winget, so it takes about half a minute and needs the network.
- Ubuntu is only looked into when it already runs; the checks never start it.
- `pc-exposure` sees the ordinary ways software adds itself. It does not look inside `\Microsoft\` tasks, Windows' own services or drivers (see the top of `scripts/health/Exposure.ps1`).

## Lessons (2026-12-14, first run)

- The lid setting is hidden from `powercfg /query`; `/qh` shows it.
- In ASR events, `Path` is the program that was stopped and `Process Name` what it reached for.
- The first week's logs still hold the install's noise (services failing to start on 2026-12-12 and 13, a shadow copy limit, Store installs retried): the service-failure warning clears once those are older than `eventDays`.
