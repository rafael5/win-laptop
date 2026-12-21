# CLAUDE.md: rules for working in this repo

This repo is the single source of truth for Rafael's Windows laptop: specs, decisions, runbooks, configuration and scripts. The laptop is changed only through what is in this repo.

## Where things are

| Path | Holds |
| --- | --- |
| `docs/specs/` | Master specs (rebuild module, desktop module, dev environment, hardening, health checks, backup and restore) |
| `docs/decisions/` | Numbered decision records; add a new file for a new decision, never rewrite history in an old one beyond marking it revised |
| `docs/runbooks/` | `README.md` (index, how to run a step, the change process), `new-machine.md` (clean install and migration, in order), one runbook per component (`apps`, `remote-access`, `updates`, `desktop`, `wsl-vista`, `ssh`, `hardening`, `health`), `install-log-2026-12.md` (the first install and its Status table) |
| `config/` | Answer file, app lists, desktop and hardening settings, health-check thresholds and expected lists, WSL settings, SSH configs and allowed public keys |
| `scripts/` | `Invoke-Rebuild.ps1` (runner: checks by default, `-Apply` to change, `-Step All` checks everything), `steps/` (one documented script per step, plus `ssh-ubuntu.sh`), `health/` (read-only health checks, and the two maintenance commands `Upgrade.ps1` and `Clean.ps1` that change the laptop with `-Apply`; decisions 0012, 0013), `modules/Rebuild.psm1` (shared helpers) |
| `bin/` | The `pc-*` commands on the user Path: one-line `.cmd` files that run the scripts in `scripts/health/` (and `pc-drift`: the runner with `-Step All`) |
| `tests/` | Pester 5 tests; run by hand when wanted, no CI (decision 0014) |

## The machine

- Dell Latitude 5320, user `rafael`, repo at `C:\Users\rafael\git\rafael5\win-laptop` (decision 0003: repos live at `~/git/<owner>/<repo>`).
- Windows 11 Pro 26H2, installed clean on 2026-12-12 and rebuilt entirely by scripts in this repo (decisions 0004, 0005, 0008, 0011; `docs/runbooks/new-machine.md`; progress in the Status table of `docs/runbooks/install-log-2026-12.md`). Role: a test laptop, not a development machine: it tests code written on the Linux Mint server (vista-forge releases, VS Code and VistA under WSL).
- Always on at home, used remotely over Tailscale (RustDesk, SSH); hardening is scoped to that (decision 0010).
- WSL 2 distro `Ubuntu-24.04` (Linux user `rafael`) runs VistA from the vista-forge setup and development. Main dev machine is a separate Linux Mint server.

## Rules

1. **Look before changing.** Start with read-only commands (`Invoke-Rebuild.ps1 -Step <name>` without `-Apply`, status checks). Before any command that changes the system, say what it changes and why, and wait for approval.
2. **Elevation is explicit.** Say when a command needs an administrator window. Do not self-elevate (`Start-Process -Verb RunAs`, scheduled-task tricks); give Rafael the admin command or ask him to open an admin session.
3. **Ask every time before:** uninstalling software, changing firewall or app control from audit to enforce, BitLocker, BIOS/firmware or Secure Boot steps, deleting files outside this repo, registry changes, Windows feature changes, or anything hard to undo. One confirmation covers one action, not a category.
4. **Everything goes through the repo.** System settings, policies and app lists live in `config/` and are applied by scripts. If a manual step is unavoidable, record it in a runbook. No ad-hoc tweaks left undocumented.
5. **No secrets, ever.** Never commit, print or paste product keys, SSH private keys, tokens, passwords, recovery keys or licence keys. Do not read the contents of key, certificate or password-database files; list paths only.
6. **Keep it simple: no over-engineering, minimalist machinery.** The least code and the fewest moving parts that do the job: plain, short scripts and static config files. Before adding a step, option, helper or test, check whether a Windows default, a one-time manual step in a runbook or a static file would do.
7. **Specs follow behaviour.** When a script's behaviour changes, update its spec in the same commit. New decisions get a new numbered file in `docs/decisions/`.
8. **Every change goes through a runbook (decision 0011).** Change `config/` or a script, or write the by-hand step into the component's runbook; check, apply (Rafael; an admin window, or a normal one where the runbook says so), check again; update the runbook, spec and decisions in the same commit. Never suggest a change to the laptop that bypasses this, and never leave a by-hand change unrecorded.

## PowerShell conventions

- Must run on **Windows PowerShell 5.1 and PowerShell 7**. On 5.1: no `??`, ternary, `-AsHashtable`, or `[short]`-style accelerators (use `[System.Int16]` etc.); `Join-Path` takes two arguments (nest it).
- Module functions return arrays with a leading comma (`return , $list`); assign results to a variable before counting or piping.
- Native commands: set `$ErrorActionPreference = 'Continue'` locally around them (5.1 turns redirected stderr into errors under Stop). Don't pass arguments containing double quotes to native commands; base64-encode scripts sent to `wsl.exe`.
- Files are ASCII; outputs are UTF-8 without BOM, sorted for stable diffs.
- Lint with `PSScriptAnalyzerSettings.psd1`; add Pester tests in `tests/` for new pure logic. There is no CI (decision 0014). Pester (6.3.0, installed 2026-12-20 for PowerShell 7; `docs/runbooks/apps.md`, By hand, once) runs the tests: in PowerShell 7, `Invoke-Pester tests`, after any change to a script or a config file. The laptop has no PSScriptAnalyzer; to lint, ask Rafael before installing it: `Install-Module PSScriptAnalyzer -Scope CurrentUser`, then `Invoke-ScriptAnalyzer -Path scripts -Recurse -Settings .\PSScriptAnalyzerSettings.psd1`.
- A new rebuild step is a new `scripts/steps/<Name>.ps1` with the same header as the others (what it checks and changes, config, admin, lessons), added to the runner's list, the rebuild module spec, a component runbook, the runbooks README and `new-machine.md`.
- A new health check is a new `scripts/health/<Name>.ps1` (checks only, never `-Apply`: a test allows it for `Upgrade` and `Clean` alone) with the same header as the others, a `bin/pc-<name>.cmd`, a line in `Health.ps1`, the health checks spec and `health.md`.
- Run steps through `.\scripts\Invoke-Rebuild.ps1`; it runs them in Windows PowerShell 5.1 even from PowerShell 7. Bash for Ubuntu goes in `scripts/steps/*.sh` (LF, via `.gitattributes`) and is run with `Invoke-RbWslRoot`.

## Git

- Small commits with clear messages; commit and push when a change is complete and its checks pass. Never force-push or rewrite published history.
- `git pull` before starting work; the repo is also edited from other machines.
