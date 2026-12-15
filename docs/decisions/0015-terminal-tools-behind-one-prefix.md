# 0015: Terminal tools, and one prefix to reach them

Date: 2026-12-15
Status: accepted

## Context

The laptop is managed from the terminal, mostly over SSH and RustDesk. It had a file browser (Yazi) and an editor (micro) but nothing to watch the workload, see what fills the disk or search quickly, and each tool has its own name to remember. Rafael asked for the usual terminal tools, made as easy to use as possible, with names that can be guessed.

## Decision

- **Eight more tools and a font**, all from winget, in `config/apps.json`: btop, dust, fastfetch, fzf, zoxide, ripgrep, fd, bat and the JetBrainsMono Nerd Font. micro and jq, already installed, are added to the list too.
- **One prefix, `x`, plus a word for the task**: `xtop`, `xdisk`, `xinfo`, `xfiles`, `xedit`, `xfind`, `xgrep`, `xview`, `xgo`, `xpick`, `xjson`. `x top` is the same as `xtop`.
- **One table** (`$XCommands` in `config/powershell/profile.ps1`) makes both forms, the Tab completion and the picker.
- **Tab shows a menu** of every match instead of cycling through them.
- **PowerShell 7 only.** Windows PowerShell 5.1 keeps its Restricted execution policy and so loads no profile.

## Why

- A name for the task (`xdisk`) is easier to guess than a tool's name (`dust`), and one prefix means `x` and Tab shows them all.
- `x` is free: only `xcopy.exe`, `xwizard.exe`, `XblGameSaveTask.exe` and the `X:` function start with it, where `t` has `tee`, `type` and more.
- Both forms because `x`, Space, Tab lists these commands alone with their descriptions (a command-name menu would mix in `xcopy` and show none), while `xtop` is one word for a name already known.
- The tools' own names are left alone, so commands copied from documentation still run.
- Loosening the 5.1 execution policy for the sake of aliases is not worth it: Windows Terminal's default profile is PowerShell 7 (`desktop.md`).

## Consequences

- The profile is still copied to `$PROFILE` by hand (`apps.md`); a change to the table needs the copy again.
- PSFzf comes from the PowerShell Gallery, not winget: a by-hand step in `apps.md`, and `pc-updates` does not see its updates.
- The Terminal font is a by-hand step in `desktop.md`, like the default profile.
- Flag completion for the tools does not carry over to the `x` names; file names still complete.
