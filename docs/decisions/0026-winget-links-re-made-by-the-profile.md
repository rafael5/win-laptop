# 0026: WinGet links re-made by the PowerShell 7 profile

Date: 2026-12-22
Status: accepted

## Context

On 2026-12-22, in an SSH session, `ll`, `la` and `claude` failed with "Program 'eza.exe' failed to run ... No application is associated with the specified file for this operation". The programs were intact. winget starts each portable, per-user tool (the terminal tools, Claude Code) through a symbolic link in `%LOCALAPPDATA%\Microsoft\WinGet\Links`. Windows (26H2, build 26300.10251) refuses, in an administrator session, to follow a link made without administrator: error 0x800701C0, "The path cannot be traversed because it contains an untrusted mount point", which PowerShell shows as the message above. Every SSH session is an administrator session (decision 0016), and so is an admin window.

winget makes the links without administrator: it refuses to install or upgrade these packages from an administrator window (decision 0020), so `winget upgrade --all` for them runs in a normal window (`updates.md`). Four links were of that kind: eza (installed 2026-12-20), and Claude Code, fastfetch and flashfetch (rewritten by an upgrade on 2026-12-21 at 09:24). The other ten still worked.

## Decision

- **The PowerShell 7 profile re-makes these links.** `Repair-WingetLink` in `config/powershell/profile.ps1` runs first in the profile: it opens each `.exe` link in the Links folder, and one that fails with 0x800701C0 is made again with the same target. A link made by an administrator session works in every session.
- It says nothing when it re-makes a link, and leaves alone a link that works or that fails any other way.

## Why

- The least machinery: one short function where the tools are used, and no change to how apps are installed or upgraded.
- It mends itself at the next SSH sign-in, whatever rewrote the link (an install, an upgrade, a by-hand `winget` command).
- In a normal window no link fails, so the function changes nothing there; it costs about 30 ms at start.
- Not done: installing the tools for all users (`--scope machine`, links in Program Files made by an administrator). It was not tried: it would mean uninstalling and reinstalling every terminal tool and changing step Apps and decision 0020, and the laptop has one account. Claude Code installs per user in any case.

## Consequences

- After a per-user upgrade in a normal window, the tools fail in SSH sessions that are already open, and in `pwsh -NoProfile`, until a PowerShell 7 session starts as administrator with the profile. Opening a new SSH session is enough.
- Windows PowerShell 5.1 has no profile (`apps.md`, The two PowerShells), so nothing re-makes the links from there.
- A test in `tests/Rebuild.Tests.ps1` plants such a link and checks the repair; it is skipped in a normal window, where the link works. If its line "an administrator session refuses a link made without administrator" ever fails, Windows follows these links again: remove the function, the test and this decision's effect.
