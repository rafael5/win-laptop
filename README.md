# win-laptop

Single source of truth for the Windows 11 Pro laptop: specs, decisions, runbooks, configuration and scripts. The laptop is changed only through this repo.

Rules for Claude Code working in this repo are in `CLAUDE.md`.

## Start here

- **Do something on the laptop** (re-harden, add an app or SSH key, update, change a setting): find its runbook in [`docs/runbooks/README.md`](docs/runbooks/README.md). Every change goes through a runbook (decision 0011).
- **Check the laptop** (healthy, secure, reachable, up to date): `pc-health`, from any folder ([`docs/runbooks/health.md`](docs/runbooks/health.md)).
- **Build a new or wiped laptop** (migration): [`docs/runbooks/new-machine.md`](docs/runbooks/new-machine.md).
- **Where the current install stands:** [`docs/runbooks/install-log-2026-12.md`](docs/runbooks/install-log-2026-12.md); open items since then are in the Routine table of [`docs/runbooks/README.md`](docs/runbooks/README.md#routine).

## Layout

| Folder | Holds |
| --- | --- |
| `docs/specs/` | Specs: rebuild module, desktop module, dev environment, hardening, health checks, backup and restore |
| `docs/decisions/` | One short record per decision: what was chosen, why, date |
| `docs/runbooks/` | Index and change process (`README.md`), new machine (clean install and migration), one runbook per component, the log of the first install |
| `config/` | Answer file, app lists, desktop and hardening settings, health-check thresholds and expected lists, WSL settings, SSH configs and allowed public keys |
| `scripts/` | `Invoke-Rebuild.ps1` runs one step (checks by default, `-Apply` to change, `-Step All` checks everything); each step is a documented script in `scripts/steps/`; health checks and the two maintenance commands in `scripts/health/`; shared helpers in `scripts/modules/` |
| `bin/` | The `pc-*` commands, on the user Path: health checks (`pc-health` runs most of them) and the maintenance commands `pc-upgrade` and `pc-clean` (`docs/runbooks/health.md`) |
| `tests/` | Pester tests, run by hand when wanted (decision 0014) |

## Rules

- No secrets in this repo. BitLocker recovery keys, SSH private keys, Tailscale auth keys and passwords live in the password manager.
- Restoring onto a new laptop means rebuilding, not cloning: clean install, clone this repo, run the rebuild steps (decision 0002).
