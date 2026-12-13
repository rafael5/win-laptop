# win-laptop

Single source of truth for the Windows laptop: specifications, decisions, runbooks, configuration, hardening scripts and run reports.

The laptop is never changed by hand. Every change is a commit to this repo, followed by an Apply run of the hardening script, and every run records the commit it applied.

Rules for Claude Code working in this repo are in `CLAUDE.md`.

## Start here (rebuild in progress, 2026-12-12)

Windows 11 Pro is installed; the rebuild follows [`docs/runbooks/clean-install-windows-11.md`](docs/runbooks/clean-install-windows-11.md). Setup ignored the answer file and made a Microsoft account (`rmric`); it was replaced by the local admin account `rafael` and then removed, profile folder included (runbook, "Setup made a Microsoft account"). Steps 1 to 4 and 5.1 (Apps) are done for `rafael`.

Next, in Windows Terminal with **Run as administrator** (Windows PowerShell 5.1 tab, not PowerShell 7):

1. Step 5.2 Firmware: an earlier scan found 8 Dell driver and app updates and no BIOS update (BIOS 1.54.0 is current). Apply them and restart.
2. Step 5.3 Desktop: run the audit first; some settings already match.
3. Steps 5.4 to 5.7, then section 6 of the runbook. Remove this section once the rebuild is done.

## Layout

| Folder | Holds |
| --- | --- |
| `docs/specs/` | Master copies of the specs: `hardening-spec.md`, `dev-environment-spec.md` and `baseline-backup-restore.md` |
| `docs/decisions/` | One short record per decision: what was chosen, why, date |
| `docs/runbooks/` | Rebuild from a clean install, recovery, adding software, release testing |
| `config/inventory/` | Baselines of installed apps and system state |
| `config/backup/` | restic backup include/exclude lists, schedule and retention |
| `config/` | The settings file and every policy it points to (firewall allow-list, app control policy, ASR rules, app lists, Firefox policy file, WSL and SSH settings, Sysmon config) |
| `scripts/` | Entry script and one module per hardening module |
| `tests/` | Automated checks for the scripts |
| `reports/` | Dated Audit and Apply reports, each naming the commit applied |

## Rules

- No secrets in this repo. BitLocker recovery keys, SSH private keys, Tailscale auth keys and passwords live in the password manager.
- Branch protection on `main`; signed commits.
- Config releases are tagged (for example `2026.12.1`) so the laptop can be rolled back to a known state.
- Tailscale access rules and RustDesk settings are managed outside the laptop; a copy of each is kept in `config/` so this repo describes the whole setup.

## Restoring onto a new laptop

Rebuild, not clone: clean Windows install, clone this repo, run Apply, restore data from the encrypted restic backup on the Mint server. See `docs/specs/baseline-backup-restore.md`.

## Status

| Part | State |
| --- | --- |
| Specs | Hardening, dev environment, baseline/backup/restore, inventory module, desktop module |
| Inventory script | Written (`scripts/Invoke-Inventory.ps1`); run it with `docs/runbooks/run-inventory.md` |
| Hardening modules | Not started |

A GitHub Actions check lints the scripts and runs the tests on PowerShell 7 and Windows PowerShell 5.1 on every push.
