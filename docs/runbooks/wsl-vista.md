# WSL, VistA, the vista-forge toolkit and VS Code

The development side: WSL 2 with Ubuntu 24.04 running VistA, the toolkit on Windows, and VS Code. Rebuild steps **Wsl** and **VistaForge**, plus VS Code by hand.

| | |
| --- | --- |
| Config | `config/wsl/.wslconfig` (16 GB, 6 processors, mirrored networking, never idle out, WSL firewall on), `config/wsl/wsl.conf` (systemd on, Windows Path appended: decision 0032) |
| Admin | Wsl: yes. VistaForge: no (your own account) |
| Needs | apps installed (`apps.md`) |
| Spec | rebuild module spec; dev environment spec, Phases 4 and 5 |

## Step Wsl

Copies `.wslconfig`, installs Ubuntu-24.04, writes `/etc/wsl.conf`, restarts WSL if either file changed, adds the scheduled task `Start Ubuntu`, then runs the toolkit's VistA setup inside Ubuntu (Docker, toolkit, VistA; about 9 GB).

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Wsl
.\scripts\Invoke-Rebuild.ps1 -Step Wsl -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Wsl
```

- Ubuntu's first start asks for a Linux user name and password: use **`rafael`**, and keep the password in Proton Pass. At the Ubuntu prompt type `exit` to let the step go on. The VistA setup's `sudo` asks for that password.
- If Windows asks for a restart after installing WSL, restart and run the `-Apply` line again.
- **Watch out:** the VistA setup may stop while VistA starts (exit code 137: out of memory). Run the `-Apply` line again; it carries on.

**The task `Start Ubuntu`** runs at your sign-in, with no window: `wsl.exe -d Ubuntu-24.04 --exec sleep infinity`. Ubuntu, and with it VistA, Docker and sshd on 2222, runs only while some `wsl.exe` is open. It does not run before anyone signs in, on purpose (decision 0010): after a restart, sign in once (through RustDesk when remote). The exception is a Windows Update restart: Windows signs you in again by itself and locks, so the task runs (`updates.md`). To start it by hand: `Start-ScheduledTask 'Start Ubuntu'`.

**Watch out:** `wsl --shutdown` stops every distro, including the task's; the step starts it again, or start it by hand as above.

## Step VistaForge

The toolkit on Windows (`m`, `v`) and its VS Code extensions, from the toolkit's own installer (it checks the release's SHA256SUMS). Also the way to move to a new toolkit release.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step VistaForge
.\scripts\Invoke-Rebuild.ps1 -Step VistaForge -Apply
```

Open a new window afterwards: the Path change applies to new windows only.

## VS Code, by hand once

Accounts (bottom left) > Backup and Sync Settings; sign in. Then run **WSL: Connect to WSL** and install the toolkit's extensions in that window too (toolkit's WINDOWS-VISTA-DEV.md, "Your editor").

## Change it

- WSL memory or processors: edit `config/wsl/.wslconfig`, then `-Step Wsl -Apply` (it restarts WSL, which stops VistA until the task runs again).
- Ubuntu settings: edit `config/wsl/wsl.conf` the same way.

## Lessons

- 2026-12-12: the first VistA setup was killed while VistA started (exit code 137, out of memory); running the step again finished it.
- 2026-12-13: starting Ubuntu at boot instead of sign-in was looked at and left out (decision 0010): the task would have to store the Windows password, or use a logon type in which WSL is unreliable.
- 2026-12-21: the toolkit's installer keeps every older version. The old versions (Windows and Ubuntu) and a week-old `vf-*` release-test folder are now deleted by `pc-clean -Apply` (decision 0022, `health.md`). Walk-through output in the home folder (`vista-patches`, `zzloop`, `user-card`, loose scripts) is disposable too, but is deleted by hand: `pc-clean` does not match those names.
- 2026-12-24: the Windows Path is appended in Ubuntu again, WSL's default (decision 0032). With it off, `explorer.exe`, `clip.exe` and `code` were not found from Ubuntu, so the laptop did not test the toolkit's WINDOWS-VISTA-DEV.md as a new user meets it. Applied on 2026-12-24 by `-Step Wsl -Apply` from an administrator window; the check afterwards shows every item `[ok]`. From Ubuntu, `code`, `explorer.exe` and `clip.exe` are found, and `m` and `v` are still Ubuntu's. The by-hand link `~/.local/bin/code`, made earlier that day, was deleted. Pester: 45 passed, 1 skipped.
