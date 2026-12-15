# Apps

The apps on the laptop, and the bundled Store apps taken off it. Rebuild step **Apps**.

| | |
| --- | --- |
| Config | `config/apps.json` (to install), `config/appx-remove.json` (to remove) |
| Admin | yes |
| Needs | the repo cloned (`new-machine.md`, section 4) |
| Spec | rebuild module spec |

Installs Windows Terminal, PowerShell 7, Claude Code, Git, GitHub CLI, VS Code, WSL, Tailscale, RustDesk, 7-Zip, Proton Pass, Dell Command | Update, StartAllBack, XMeters and Yazi, and removes the bundled extras for all users and from the Windows image. RustDesk isn't in winget: the step installs the latest `.msi` from its GitHub releases.

## Run

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Apps
.\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Apps
```

The check lists Ubuntu as `[other]`: `wsl-vista.md` installs it.

## By hand, once

- **GitHub CLI:** `gh auth login` (lets Claude Code read CI results and pull requests).
- **PowerShell profile:** in PowerShell 7, `New-Item -ItemType Directory -Force (Split-Path $PROFILE); Copy-Item config\powershell\profile.ps1 $PROFILE`. It adds `y`, which opens Yazi and leaves the shell in the folder it was in on quit. Windows PowerShell 5.1 is left without it: its execution policy blocks profiles.
- Sign-ins for Tailscale, RustDesk, StartAllBack and VS Code belong to their runbooks (`remote-access.md`, `desktop.md`, `wsl-vista.md`).

## Change it

- **Add an app:** add an entry to `config/apps.json` (its winget ID: `winget search <name>`), run the check, then `-Apply`. If it listens on the network, also decide its firewall rule (`hardening.md`).
- **Remove an app:** take it out of `config/apps.json` and uninstall it by hand (`winget uninstall --id <id>`); uninstalls are asked for each time (CLAUDE.md rule 3).
- **Remove another bundled app:** add its package name to `config/appx-remove.json`. A test keeps the Store, App Installer, Terminal and Calculator off that list.

## Watch out

- Claude Code and VS Code install per user: run this step again in any other account that needs them.
- The step refuses to run in PowerShell 7 as administrator (the Store-app commands fail there with "Class not registered"); the runner uses 5.1 for you.
- A RustDesk update may re-add its open firewall rule: run the Harden check afterwards (`hardening.md`).
