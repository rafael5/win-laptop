# CLAUDE.md: rules for working in this repo

This repo is the single source of truth for Rafael's Windows laptop: specs, decisions, runbooks, configuration and scripts. The laptop is changed only through what is in this repo.

## Where things are

| Path | Holds |
| --- | --- |
| `docs/specs/` | Master specs (rebuild module, desktop module, dev environment, hardening, backup and restore) |
| `docs/decisions/` | Numbered decision records; add a new file for a new decision, never rewrite history in an old one beyond marking it revised |
| `docs/runbooks/` | `clean-install-windows-11.md` (the procedure) and `install-log-2026-12.md` (what happened on the first run, and its Status table) |
| `config/` | Answer file, app lists, desktop and hardening settings, WSL settings, SSH configs and allowed public keys |
| `scripts/` | `Invoke-Rebuild.ps1` (runner: checks by default, `-Apply` to change, `-Step All` checks everything), `steps/` (one documented script per step, plus `ssh-ubuntu.sh`), `modules/Rebuild.psm1` (shared helpers) |
| `tests/` | Pester 5 tests; run in GitHub Actions on PowerShell 7 and Windows PowerShell 5.1 |

## The machine

- Dell Latitude 5320, user `rafael`, repo at `C:\Users\rafael\git\rafael5\win-laptop` (decision 0003: repos live at `~/git/<owner>/<repo>`).
- Windows 11 Pro 26H2, installed clean on 2026-12-12 and rebuilt entirely by scripts in this repo (decisions 0004, 0005, 0008; `docs/runbooks/clean-install-windows-11.md`; progress in the Status table of `docs/runbooks/install-log-2026-12.md`). Role: Windows dev and test laptop for vista-forge releases, VS Code and VistA under WSL.
- WSL 2 distro `Ubuntu-24.04` (Linux user `rafael`) runs VistA from the vista-forge setup and development. Main dev machine is a separate Linux Mint server.

## Rules

1. **Look before changing.** Start with read-only commands (`Invoke-Rebuild.ps1 -Step <name>` without `-Apply`, status checks). Before any command that changes the system, say what it changes and why, and wait for approval.
2. **Elevation is explicit.** Say when a command needs an administrator window. Do not self-elevate (`Start-Process -Verb RunAs`, scheduled-task tricks); give Rafael the admin command or ask him to open an admin session.
3. **Ask every time before:** uninstalling software, changing firewall or app control from audit to enforce, BitLocker, BIOS/firmware or Secure Boot steps, deleting files outside this repo, registry changes, Windows feature changes, or anything hard to undo. One confirmation covers one action, not a category.
4. **Everything goes through the repo.** System settings, policies and app lists live in `config/` and are applied by scripts. If a manual step is unavoidable, record it in a runbook. No ad-hoc tweaks left undocumented.
5. **No secrets, ever.** Never commit, print or paste product keys, SSH private keys, tokens, passwords, recovery keys or licence keys. Do not read the contents of key, certificate or password-database files; list paths only.
6. **Keep it simple: no over-engineering, minimalist machinery.** The least code and the fewest moving parts that do the job: plain, short scripts and static config files. Before adding a step, option, helper or test, check whether a Windows default, a one-time manual step in a runbook or a static file would do.
7. **Specs follow behaviour.** When a script's behaviour changes, update its spec in the same commit. New decisions get a new numbered file in `docs/decisions/`.

## PowerShell conventions

- Must run on **Windows PowerShell 5.1 and PowerShell 7**. On 5.1: no `??`, ternary, `-AsHashtable`, or `[short]`-style accelerators (use `[System.Int16]` etc.); `Join-Path` takes two arguments (nest it).
- Module functions return arrays with a leading comma (`return , $list`); assign results to a variable before counting or piping.
- Native commands: set `$ErrorActionPreference = 'Continue'` locally around them (5.1 turns redirected stderr into errors under Stop). Don't pass arguments containing double quotes to native commands; base64-encode scripts sent to `wsl.exe`.
- Files are ASCII; outputs are UTF-8 without BOM, sorted for stable diffs.
- Lint with `PSScriptAnalyzerSettings.psd1`; add Pester tests in `tests/` for new pure logic.
- A new rebuild step is a new `scripts/steps/<Name>.ps1` with the same header as the others (what it checks and changes, config, admin, lessons), added to the runner's list, the rebuild module spec and the runbook.
- Run steps through `.\scripts\Invoke-Rebuild.ps1`; it runs them in Windows PowerShell 5.1 even from PowerShell 7. Bash for Ubuntu goes in `scripts/steps/*.sh` (LF, via `.gitattributes`) and is run with `Invoke-RbWslRoot`.

## Git

- Small commits with clear messages; commit and push when a change is complete and its checks pass. Never force-push or rewrite published history.
- `git pull` before starting work; the repo is also edited from other machines.
