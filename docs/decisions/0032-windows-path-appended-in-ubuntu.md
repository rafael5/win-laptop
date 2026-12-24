# 0032: The Windows Path is appended in Ubuntu

Date: 2026-12-24
Status: accepted

## Context

`config/wsl/wsl.conf` set `appendWindowsPath=false`, so Ubuntu's PATH held no Windows folders. Walking through the toolkit's WINDOWS-VISTA-DEV.md on this laptop, `code` was not found from Ubuntu, nor `explorer.exe` or `clip.exe`. A new user has WSL's default, `true`, and all three work. The laptop's role is to test the toolkit as its users meet it.

## Decision

- **`appendWindowsPath=true`** in `config/wsl/wsl.conf`, WSL's default. Step Wsl writes it to `/etc/wsl.conf` and restarts WSL.

## Why

- The toolkit's Windows page relies on Windows programs run by name from Ubuntu: `code .` and `explorer.exe .`. Testing it with the Windows Path off tested a setup no user has.
- Linking each Windows program into `~/.local/bin` would be by-hand machinery for what one default setting does.

## Consequences

- Windows programs run from Ubuntu by name, with `.exe` (`code` without).
- Ubuntu's PATH is longer, and a command not found in Ubuntu is looked for in the Windows folders too.
- The toolkit on Windows (`m.exe`, `v.exe`) is visible in Ubuntu as `m.exe` and `v.exe`; `m` and `v` are still Ubuntu's, whose folder comes first.
