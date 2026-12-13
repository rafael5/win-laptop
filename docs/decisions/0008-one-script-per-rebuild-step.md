# 0008: One script per rebuild step; the runbook is a clean procedure

Date: 2026-12-13
Status: accepted (revises the layout in the rebuild module spec); runbook layout revised by decision 0011

## Decision

`scripts/Invoke-Rebuild.ps1` was one 290-line script with every step inside a `switch`. It is now a short runner, and each step is its own documented script:

| File | Holds |
| --- | --- |
| `scripts/Invoke-Rebuild.ps1` | Picks the step (or `All`, checks only) and runs it, always in Windows PowerShell 5.1 |
| `scripts/steps/<Step>.ps1` | One step: what it checks and changes, its config, whether it needs admin, and the lessons from the first install, at the top of the file |
| `scripts/steps/ssh-ubuntu.sh` | The Ubuntu half of step Ssh, as a real bash file instead of strings inside PowerShell |
| `scripts/modules/Rebuild.psm1` | Shared helpers: config paths, output, admin check, native commands, the settings loop, running a script inside Ubuntu |

The commands stay the same (`.\scripts\Invoke-Rebuild.ps1 -Step Ssh -Apply`). A step script can also be run on its own.

Two behaviours moved: the `Start Ubuntu` task belongs to step Wsl (it keeps Ubuntu running for VistA as much as for sshd), and step Ssh now runs before Harden, which is last.

The runbook (`docs/runbooks/clean-install-windows-11.md`) becomes the procedure only, in the order that avoids the mistakes of the first run. What happened on that run, and the Status table, moved to `docs/runbooks/install-log-2026-12.md`.

## Why

- A change to one step touched a file holding all of them; reading one step meant reading past six others.
- The Ubuntu sshd setup was bash written as PowerShell strings, hard to read and impossible to lint.
- Running steps in 5.1 from the runner removes a mistake made twice: starting a step from PowerShell 7 (Claude Code's shell, or Terminal's default once changed), where the Store-app commands fail.
- The runbook mixed instructions with history; whoever reinstalls needs the instructions, in the right order, with the pitfalls next to the step they belong to.

## Consequences

- New step: add `scripts/steps/<Name>.ps1` (with the same header), add the name to the runner's list, and to the rebuild module spec and runbook. A test checks that every step name has a script with a synopsis and `-Apply`.
- CI also syntax-checks the bash files; `.gitattributes` keeps them LF.
