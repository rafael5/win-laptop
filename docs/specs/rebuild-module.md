# Rebuild module spec

Dec 12, 2026

`scripts/Invoke-Rebuild.ps1 -Step <name>` turns a clean Windows 11 Pro install into the laptop this repo describes (decision 0005). Each step reports what it would change; nothing changes without `-Apply`. Run from an administrator Windows Terminal, in the order of `docs/runbooks/clean-install-windows-11.md`. Helpers are in `scripts/modules/Rebuild.psm1`; tests in `tests/Rebuild.Tests.ps1`. Kept deliberately small: anything a Windows default or a one-time manual step covers is left out.

| Step | Config | With -Apply |
| --- | --- | --- |
| Apps | `config/apps.json`, `config/appx-remove.json` | Installs missing winget apps; installs the latest RustDesk `.msi` from GitHub (not in winget); removes the listed bundled Store apps for all users and from the image. Refuses to run as admin in PowerShell 7, where `Get-AppxProvisionedPackage` fails ("Class not registered"). Claude Code and VS Code install per user: run this step again in each account that needs them |
| Firmware | none | Dell Command \| Update (`dcu-cli.exe` under `Program Files (x86)`, where the winget package puts it, or `Program Files`) applies BIOS, firmware and driver updates, no automatic restart (BitLocker suspended for one restart if on) |
| Desktop | `config/desktop/settings.json` | Sets the desktop settings that differ (desktop module spec). HKLM settings need admin |
| Wsl | `config/wsl/.wslconfig`, `config/wsl/wsl.conf` | Copies `.wslconfig`, installs Ubuntu-24.04 (asks for a Linux user and password), writes `/etc/wsl.conf`, then runs the vista-forge toolkit's `setup-wsl-vista-dev.sh` inside Ubuntu (Docker, toolkit, disposable VistA) unless `vehu-dev:ready` exists |
| VistaForge | none | Runs the toolkit's own `install-windows.ps1` (checks SHA256SUMS, puts `m` and `v` on the Path, installs the VS Code extensions) |
| Harden | `config/hardening/settings.json` | Sets the hardening settings that differ (hardening spec, "What -Step Harden sets now"). Admin; restart afterwards |
| Ssh | `config/ssh/sshd_config`, `config/ssh/sshd-wsl.conf`, `config/ssh/authorized_keys` | Windows: adds the OpenSSH Server capability, writes `sshd_config` and `administrators_authorized_keys` (Administrators and SYSTEM only), SSH shell Windows PowerShell 5.1, sshd automatic, firewall rule `OpenSSH-Server-In-TCP` limited to the tailnet (100.64.0.0/10 and fd7a:115c:a1e0::/48). Ubuntu: writes `/etc/ssh/sshd_config.d/laptop.conf` (port 2222), installs `openssh-server` with `policy-rc.d` holding back its own start (port 22 is Windows sshd's, shared in mirrored networking) and `~rafael/.ssh/authorized_keys`, runs `ssh.service` instead of `ssh.socket`; Hyper-V firewall rule `WSL-SSH-2222` from the tailnet; scheduled task `Start Ubuntu` (at your sign-in, no window: `conhost --headless wsl.exe -d Ubuntu-24.04 --exec sleep infinity`) keeps Ubuntu, and so port 2222, running while you are signed in. Keys only, user `rafael` only, tailnet only. Refuses to run without a key in `authorized_keys` |

Desktop and Harden share one settings loop: a `[change]` line shows the current value and the wanted one; with `-Apply`, a write Windows refuses is reported as `[failed]`, the other settings are still set, and the step then fails naming what was not set.

Not scripted, on purpose: Windows Terminal (defaults; choose PowerShell 7 as default profile once), VS Code extensions and settings (Settings Sync), StartAllBack and XMeters (set up by hand once; their settings are not kept in the repo).

`config/install/autounattend.xml` answers only the out-of-box setup: US English, Eastern time, local administrator `rafael` with no password (one is set at first sign-in), Microsoft account screens hidden, recommended diagnostic settings off. Edition, product key and disk are chosen by hand.
