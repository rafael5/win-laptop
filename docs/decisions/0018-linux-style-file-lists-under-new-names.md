# 0018: Linux-style file lists under new names

Date: 2026-12-20
Status: accepted (revised by decisions 0027 and 0031)

## Context

Rafael asked for PowerShell 7 to behave like Linux for basic commands (`ls -l`, `ls -a`, `pwd`), with the condition that every script keeps working. In PowerShell, `ls`, `cat`, `rm`, `cp` and `mv` are aliases for cmdlets; `pwd` already works.

## Decision

- **eza** (winget `eza-community.eza`, in `config/apps.json`) draws the file lists.
- **New names only**, in `config/powershell/profile.ps1`: `ll` (long list), `la` (long list with hidden files), `l` (short list). Defined only if eza is installed.
- **No built-in alias is removed or redefined**, and no coreutils port goes on the Path.

## Why

- Scripts run from the prompt share the session, and `pwsh -File` loads the profile unless given `-NoProfile`: a redefined `ls` would reach them. New names cannot.
- Flags clash: `ls -r` is `-Recurse` in PowerShell, reverse order in Linux. A wrapper cannot honour both.
- Coreutils ports (uutils, Git's `usr\bin`) put names such as `sort.exe` and `find.exe` ahead of Windows' own on the Path and break batch files. eza adds one `eza.exe` that clashes with nothing.

## Consequences

- `ls -l` still fails; type `ll`. A PSReadLine Enter handler that rewrites typed `ls -...` lines was considered and left out for now.
- The lists are text: pipe `Get-ChildItem` (or `ls`), not `ll`, into other cmdlets.
- PowerShell 7 only, like the rest of the profile.
