# CLAUDE.md: rules for working in this repo

This repo is the single source of truth for Rafael's Windows laptop: specs, decisions, runbooks, configuration, scripts and run reports. The laptop is changed only through what is in this repo.

## Where things are

| Path | Holds |
| --- | --- |
| `docs/specs/` | Master specs (hardening, dev environment, baseline/backup/restore, inventory module, desktop module, rebuild module) |
| `docs/decisions/` | Numbered decision records; add a new file for a new decision, never rewrite history in an old one beyond marking it revised |
| `docs/runbooks/` | Step-by-step procedures (run-inventory, clean-install-windows-11; upgrade-to-windows-11 is superseded) |
| `config/` | Settings, policies, app lists, inventory captures (`config/inventory/<label>/`), desktop config |
| `scripts/` | `Invoke-Inventory.ps1`, `Invoke-Rebuild.ps1` (audit by default, `-Apply` to change), `Find-ValuableFiles.ps1`, `modules/` |
| `tests/` | Pester 5 tests; run in GitHub Actions on PowerShell 7 and Windows PowerShell 5.1 |
| `reports/` | Inventory summaries, diffs, reviews |

## The machine

- Dell Latitude 5320, user `rafael`, repo at `C:\Users\rafael\git\rafael5\win-laptop` (decision 0003: repos live at `~/git/<owner>/<repo>`).
- Windows 10 Pro 22H2 (retail licence), to be wiped and installed clean with Windows 11 Pro, then rebuilt entirely by scripts in this repo (decisions 0004, 0005; `docs/runbooks/clean-install-windows-11.md`). Role: Windows dev and test laptop for vista-forge releases, VS Code and VistA under WSL.
- WSL 2 distro `Ubuntu` runs VistA and development (after the rebuild: `Ubuntu-24.04`, VistA from the vista-forge setup). Main dev machine is a separate Linux Mint server.

## Rules

1. **Look before changing.** Start with read-only commands (inventory Capture/Diff, status checks). Before any command that changes the system, say what it changes and why, and wait for approval.
2. **Elevation is explicit.** Say when a command needs an administrator window. Do not self-elevate (`Start-Process -Verb RunAs`, scheduled-task tricks); give Rafael the admin command or ask him to open an admin session.
3. **Ask every time before:** uninstalling software, changing firewall or app control from audit to enforce, BitLocker, BIOS/firmware or Secure Boot steps, deleting files outside this repo, registry changes, Windows feature changes, or anything hard to undo. One confirmation covers one action, not a category.
4. **Everything goes through the repo.** System settings, policies and app lists live in `config/` and are applied by scripts. If a manual step is unavoidable, record it in a runbook. No ad-hoc tweaks left undocumented.
5. **No secrets, ever.** Never commit, print or paste product keys, SSH private keys, tokens, passwords, recovery keys or licence keys. Do not read the contents of key, certificate or password-database files; list paths only. Scans that list personal file names write to the Desktop, never to the repo.
6. **Keep the baseline.** `config/inventory/baseline-0/` is never edited or overwritten.
7. **Keep it simple: no over-engineering, minimalist machinery.** The least code and the fewest moving parts that do the job: plain, short scripts and static config files. Before adding a step, option, helper or test, check whether a Windows default, a one-time manual step in a runbook or a static file would do.
8. **Specs follow behaviour.** When a script's behaviour changes, update its spec in the same commit. New decisions get a new numbered file in `docs/decisions/`.

## PowerShell conventions

- Must run on **Windows PowerShell 5.1 and PowerShell 7**. On 5.1: no `??`, ternary, `-AsHashtable`, or `[short]`-style accelerators (use `[System.Int16]` etc.); `Join-Path` takes two arguments (nest it).
- Module functions return arrays with a leading comma (`return , $list`); assign results to a variable before counting or piping.
- Native commands: set `$ErrorActionPreference = 'Continue'` locally around them (5.1 turns redirected stderr into errors under Stop). Don't pass arguments containing double quotes to native commands; base64-encode scripts sent to `wsl.exe`.
- Files are ASCII; outputs are UTF-8 without BOM, sorted for stable diffs.
- Lint with `PSScriptAnalyzerSettings.psd1`; add Pester tests in `tests/` for new pure logic.

## Git

- Small commits with clear messages; commit and push when a change is complete and its checks pass. Never force-push or rewrite published history.
- `git pull` before starting work; the repo is also edited from other machines.
