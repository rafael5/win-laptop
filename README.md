# windows-laptop

Single source of truth for the Windows laptop: specifications, decisions, runbooks, configuration, hardening scripts and run reports.

The laptop is never changed by hand. Every change is a commit to this repo, followed by an Apply run of the hardening script, and every run records the commit it applied.

## Layout

| Folder | Holds |
| --- | --- |
| `docs/specs/` | Master copies of the specs: `hardening-spec.md` and `dev-environment-spec.md` |
| `docs/decisions/` | One short record per decision: what was chosen, why, date |
| `docs/runbooks/` | Rebuild from a clean install, recovery, adding software, release testing |
| `config/` | The settings file and every policy it points to (firewall allow-list, app control policy, ASR rules, app lists, Firefox policy file, WSL and SSH settings, Sysmon config) |
| `scripts/` | Entry script and one module per hardening module |
| `tests/` | Automated checks for the scripts |
| `reports/` | Dated Audit and Apply reports, each naming the commit applied |

## Rules

- No secrets in this repo. BitLocker recovery keys, SSH private keys, Tailscale auth keys and passwords live in the password manager.
- Branch protection on `main`; signed commits.
- Config releases are tagged (for example `2026.12.1`) so the laptop can be rolled back to a known state.
- Tailscale access rules and RustDesk settings are managed outside the laptop; a copy of each is kept in `config/` so this repo describes the whole setup.

## Status

Specs only. Scripts and configuration come next, module by module, starting with Audit mode.
