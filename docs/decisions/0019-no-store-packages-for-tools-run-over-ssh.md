# 0019: No Store (MSIX) packages for tools run over SSH

Date: 2026-12-20
Status: accepted

## Context

The laptop is used mostly over SSH and RustDesk. winget installs some packages as Store (MSIX) apps: PowerShell 7, Oh My Posh, Windows Terminal, WSL and Proton Pass have only MSIX as winget's default. A Store app is started through an execution alias in `%LOCALAPPDATA%\Microsoft\WindowsApps`, a stub that is not a real file, and runs in a per-user app container. Over SSH this failed three ways:

- 2026-12-15: sshd refused every login with the alias as `DefaultShell` ("shell ... does not exist").
- 2026-12-15: a Store `pwsh` left running in an SSH session locked the desktop out of PowerShell 7 ("Cannot add process ... to Desktop AppX container").
- 2026-12-20: `pwsh` typed in an SSH session failed with "Program 'pwsh.exe' failed to run: Access is denied".

Decision 0012 chose Windows PowerShell 5.1 for the `pc-*` commands partly because of this; that reason no longer holds, but the `.cmd` design stays.

## Decision

- **Command-line tools that run over SSH are installed from a real installer (MSI or EXE), never as Store packages.** In `config/apps.json` an `installerType` field holds them to one installer type; step Apps passes it to winget as `--installer-type` and pins the package, so `winget upgrade --all` (`pc-update`) can't swap it for the MSIX.
- **PowerShell 7** is the `.msi` (`installerType` `wix`) in `C:\Program Files\PowerShell\7`, and is the SSH shell (step Ssh). Its MSI release lags the Store's (7.6.11 on 2026-12-20, when the Store had 7.7.1): upgrade it on purpose, `winget upgrade --id Microsoft.PowerShell --installer-type wix`, once winget offers a newer `.msi`.
- **Oh My Posh** stays MSIX (winget has nothing else) but is not started in SSH sessions: the profile skips it when `SSH_CONNECTION` is set.
- Desktop-only apps (Windows Terminal, Proton Pass) may stay MSIX. WSL stays MSIX: `C:\Windows\System32\wsl.exe` comes first on the Path and works over SSH.

## Why

- A real file in Program Files is started the same way by every logon type: desktop, SSH, scheduled task.
- A pin is one winget command, kept by winget itself; no wrapper around `upgrade --all` is needed.
- Turning off the prompt over SSH is one condition in the profile, and SSH sessions start faster without it.

## Consequences

- PowerShell 7 can be a minor version behind the Store's.
- `pc-update` lists PowerShell 7's upgrade but skips it; `winget pin list` shows why.
- SSH sessions have the plain prompt.
