# 0017: Oh My Posh prompt and Terminal-Icons

Date: 2026-12-15
Status: accepted

## Context

Rafael asked for the PowerShell counterpart of oh-my-zsh / oh-my-bash. PowerShell has no single bundle; the parts come separately. History search, suggestions as you type (PSReadLine), folder jumping (zoxide), fuzzy search (PSFzf) and short command names (decision 0015) were already there. Missing: a prompt with git information, and file icons.

## Decision

- **Oh My Posh** (winget `JanDeDobbeleer.OhMyPosh`, in `config/apps.json`) draws the prompt: folder, git branch and status, how long the last command took. Its default theme.
- **Terminal-Icons** (PowerShell Gallery module) adds icons and colours by file type to `ls`.
- Both are loaded by `config/powershell/profile.ps1`, each only if installed, so the profile still works without them.

## Why

- Oh My Posh is the most used prompt engine for PowerShell, is in winget (so `pc-updates` sees its updates) and works with the Nerd Font already installed (decision 0015).
- Terminal-Icons is the usual module for icons; one line in the profile.

## Consequences

- PowerShell 7 only, like the rest of the profile: over SSH, after `pwsh`.
- Terminal-Icons comes from the Gallery: a by-hand step in `apps.md`, and `pc-updates` does not see its updates (as with PSFzf).
- A new prompt takes a moment to start; if it feels slow, remove the Oh My Posh lines from the profile.
