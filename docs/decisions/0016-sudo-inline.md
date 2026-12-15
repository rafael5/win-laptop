# 0016: Windows sudo on, inline mode

Date: 2026-12-15
Status: accepted

## Context

Rafael asked how to turn a normal PowerShell window into an admin one. A window can't be elevated in place; `Start-Process pwsh -Verb RunAs` opens a second one. Windows 11 has `sudo`, which runs one command as administrator from a normal window. On 2026-12-15 it was found already on, in "Force New Window" mode (`HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Sudo`, `Enabled` = 1), set outside the repo.

## Decision

- `sudo` on in **inline** mode (`Enabled` = 3): the elevated command runs in the same window, like sudo on Linux.
- Set by step Harden as HRD-P15 in `config/hardening/settings.json`, so a rebuild sets it and the check shows drift.

## Why

- Inline is what was asked for: the output stays in the window, with no second window to find.
- UAC still asks for the password every time (HRD-P01), on the secure desktop (HRD-P02).
- Decision 0010's scope (an always-on home laptop, used remotely) makes the inline mode's weaker isolation acceptable.

## Consequences

- In inline mode a non-admin program running in the same console could send input to the elevated command (Microsoft's warning for this mode). The other modes are 1 (new window) and 2 (inline, input disabled); switching is one value in the settings file.
- Over SSH sudo isn't needed: the session is already elevated.
