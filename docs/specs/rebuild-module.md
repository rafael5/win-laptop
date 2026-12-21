# Rebuild module spec

Dec 12, 2026 · revised Dec 20, 2026 (decisions 0008, 0011, 0019, 0020)

The rebuild turns a clean Windows 11 Pro install into the laptop this repo describes (decision 0005). It is a set of steps, each one script, run in the order of `docs/runbooks/new-machine.md`; each step has a component runbook (`docs/runbooks/README.md`) and can be re-run on its own at any time. Kept deliberately small: anything a Windows default or a one-time manual step covers is left out.

## Layout

| File | Role |
| --- | --- |
| `scripts/Invoke-Rebuild.ps1` | The runner: `-Step <name>` checks one step, `-Apply` changes what differs, `-Step All` checks every step in order; in a normal window it shows Firmware and Ssh as `[skipped]` (they need administrator even to check) and checks the rest. Runs steps in Windows PowerShell 5.1 even when started from PowerShell 7 |
| `scripts/steps/<Step>.ps1` | One step each. Its header says what it checks and changes, its config, whether it needs admin, and lessons from the first install. Can be run on its own: `.\scripts\steps\Ssh.ps1 [-Apply]` |
| `scripts/steps/ssh-ubuntu.sh` | Bash run as root inside Ubuntu by step Ssh (`check` or `apply`) |
| `scripts/modules/Rebuild.psm1` | Shared helpers (config paths, `[ok]`/`[change]` output, admin check, native commands, the settings loop, running a script in Ubuntu), and the helpers of the health checks (health checks spec) |
| `tests/Rebuild.Tests.ps1` | Pester tests: pure helpers, config file shapes, every step has a documented script, every `bin/` command runs a documented script |

## How every step behaves

- Without `-Apply` nothing changes. Each line is `[ok]`, or says what `-Apply` would do (`[change]`, `[install]`, `[copy]`...). `[by hand]` marks something a person must do first.
- With `-Apply` the step does only what is missing, so a failed or interrupted step is fixed by running it again.
- Steps that need administrator stop with a clear message in a normal window; nothing elevates itself.
- Desktop and Harden share one settings loop (`Invoke-RbSettingsFile`): a `[change]` line shows the current value and the wanted one; with `-Apply`, a write Windows refuses is reported as `[failed]`, the others are still set, and the step then fails naming what was not set.

## Steps

| Step | Config | Checks, and with -Apply does | Admin |
| --- | --- | --- | --- |
| Apps | `config/apps.json`, `config/appx-remove.json` | Installs missing winget apps (with `--installer-type` and a winget pin for apps that have `installerType`: PowerShell 7's `.msi`, decision 0019), and the latest RustDesk `.msi` from GitHub (not in winget); removes the listed bundled Store apps for all users and from the image. Claude Code and VS Code install per user. `-Apply` runs with or without administrator (decision 0020): winget refuses portable, per-user packages (the single-file terminal tools) as administrator, so those install from a normal window; RustDesk and the Store-app removals happen only as administrator. Each run names what is left for the other window | yes, then once more without |
| Firmware | none | Dell Command \| Update (`dcu-cli.exe`) scans, or applies BIOS, firmware and driver updates without restarting (BitLocker suspended for one restart if on) | yes |
| Desktop | `config/desktop/settings.json` | The desktop settings (desktop module spec). Per user | only for HKLM entries |
| Wsl | `config/wsl/.wslconfig`, `config/wsl/wsl.conf` | Copies `.wslconfig`; installs Ubuntu-24.04 (Linux user `rafael`); writes `/etc/wsl.conf`; restarts WSL if either changed; adds the task `Start Ubuntu` (at sign-in, no window: `conhost --headless wsl.exe -d Ubuntu-24.04 --exec sleep infinity`, because Ubuntu runs only while a `wsl.exe` is open) and starts it; runs the toolkit's `setup-wsl-vista-dev.sh` inside Ubuntu unless `vehu-dev:ready` exists | yes |
| VistaForge | none | Runs the toolkit's own `install-windows.ps1` (checks SHA256SUMS, puts `m` and `v` on the Path, installs the VS Code extensions) | no |
| Ssh | `config/ssh/sshd_config`, `config/ssh/sshd-wsl.conf`, `config/ssh/authorized_keys` | Checks Tailscale is signed in. Windows: OpenSSH Server capability, `sshd_config`, `administrators_authorized_keys` (Administrators and SYSTEM only), SSH shell PowerShell 7 (`C:\Program Files\PowerShell\7\pwsh.exe`; Windows PowerShell 5.1 if that is missing), sshd automatic and running, firewall rule `OpenSSH-Server-In-TCP` limited to the tailnet. Ubuntu (`ssh-ubuntu.sh`): `openssh-server` on port 2222 (installed with its own start held back, since Windows sshd has 22 in mirrored networking), `~rafael/.ssh/authorized_keys`, `ssh.service` instead of `ssh.socket`; Hyper-V firewall rule `WSL-SSH-2222` limited to the tailnet. Tailnet means 100.64.0.0/10 and fd7a:115c:a1e0::/48. Refuses to run without a key in `authorized_keys` | yes |
| Harden | `config/hardening/settings.json` | The hardening settings (hardening spec, "What -Step Harden sets now"), and RustDesk's inbound firewall rules limited to Tailscale addresses. Last step; restart afterwards | yes |

SSH design and the reasons behind it: dev environment spec, Phase 4, "OpenSSH server (as built)".

## Not scripted, on purpose

Windows Terminal's default profile and font, the PowerShell profile (`config/powershell/profile.ps1`) and the PSFzf and Terminal-Icons modules, Yazi's settings and colour theme and the `EDITOR` variable, VS Code settings (Settings Sync), StartAllBack and XMeters set-up, folder toolbars, Firefox as the default browser (Windows protects the choice from scripts), signing in to Firefox Sync (brings the PWAsForFirefox extension), the widgets policy (Windows refuses it from a script), signing in to Tailscale, the VA desktop sign-in through Citrix Workspace with the PIV card, RustDesk's security settings, the Tailscale access rules and Windows Update active hours. They are by-hand steps in the component runbooks.

## Answer file

`config/install/autounattend.xml` answers only the out-of-box setup: US English, Eastern time, local administrator `rafael` with no password (one is set at first sign-in), Microsoft account screens hidden, recommended diagnostic settings off. Edition, product key and disk are chosen by hand. On 2026-12-12 setup ignored it (`docs/runbooks/new-machine.md`, section 2).
