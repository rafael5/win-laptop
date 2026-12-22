# 0025: Clear and list under new names (cl, cla)

Date: 2026-12-21
Status: revised by decision 0030 (extended decision 0018)

## Context

Rafael asked for `cls` to run "clear; l" and `cla` to run "clear; l -a", for a Linux-like view of the files, without clashing with any script.

## Decision

- Two functions in `config/powershell/profile.ps1`, beside `ll`, `la` and `l` and only if eza is installed: `cl` (`Clear-Host`, then `l`) and `cla` (`Clear-Host`, then `l -a`). Extra arguments pass through to eza.
- `cls` and `clear` stay the built-in aliases for `Clear-Host`.

## Why

- A PowerShell alias names one command and takes no arguments, so "clear; l" has to be a function.
- `cls` is a built-in alias that scripts call; redefined, it would print a file list in any script run from the prompt (the reason in decision 0018). No alias, function, cmdlet or program on the laptop was named `cl` or `cla`.

## Consequences

- `cl.exe` is the Microsoft C/C++ compiler. If Visual Studio or its Build Tools are ever installed, the `cl` function hides it at the PowerShell 7 prompt; rename the function then.
