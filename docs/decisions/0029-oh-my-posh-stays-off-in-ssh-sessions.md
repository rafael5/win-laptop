# 0029: Oh My Posh stays off in SSH sessions

Date: 2026-12-22
Status: accepted

## Context

Decision 0019 turned the Oh My Posh prompt off in SSH sessions as one line among its rules for Store (MSIX) packages. It read as a stopgap: off until Oh My Posh can be installed some other way. On 2026-12-22 Rafael weighed it on its own and decided it stays off, on purpose.

## Decision

**The Oh My Posh prompt does not run in an SSH session to the laptop.** An SSH session has PowerShell's own plain prompt; a window at the laptop has Oh My Posh. The profile (`config/powershell/profile.ps1`) skips `oh-my-posh init` when `SSH_CONNECTION` is set.

This holds even if Oh My Posh later comes as something other than a Store package: turning it on over SSH takes a new decision.

## Why

- **It breaks things.** Oh My Posh is a Store (MSIX) package, and Store packages started over SSH have broken this laptop three times (decision 0019; `ssh.md`, Lessons 2026-12-15 and 2026-12-20). The worst: on 2026-12-15 a Store program left running in an SSH session locked the desktop out of PowerShell 7 ("Cannot add process ... to Desktop AppX container"), until the SSH session's processes were killed. The program then was the Store PowerShell, not Oh My Posh; Oh My Posh is the same kind of package, started the same way. There is no record of Oh My Posh itself being tried over SSH, and it is not worth trying: the failure takes the desktop's shell with it.
- **It costs something in every session.** It runs a program before each prompt is drawn, in a session that already goes over the network. Not measured here.
- **It gives little there.** The prompt adds looks, the git branch and status, and the time of the last command. Its symbols need a Nerd Font in the terminal that connects, or they show as boxes. The plain prompt reads the same in any terminal.

## Consequences

- The prompt is one of the differences between an SSH session and a window at the laptop (`ssh.md`, section 5). It is meant, not a fault to repair.
- Over SSH the git branch is not in the prompt: `git status`. A plain PowerShell prompt that shows the branch was considered and not built.
- Measured on 2026-12-22 in a new SSH session: the profile loaded and the prompt was not Oh My Posh's.
