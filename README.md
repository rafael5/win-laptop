# win-laptop

Single source of truth for the Windows 11 Pro laptop: specs, decisions, runbooks, configuration and scripts. The laptop is changed only through this repo.

Rules for Claude Code working in this repo are in `CLAUDE.md`.

## Start here

To (re)build the laptop, follow [`docs/runbooks/clean-install-windows-11.md`](docs/runbooks/clean-install-windows-11.md). The current install (2026-12-12) and what is still to do are in [`docs/runbooks/install-log-2026-12.md`](docs/runbooks/install-log-2026-12.md).

## Layout

| Folder | Holds |
| --- | --- |
| `docs/specs/` | Specs: rebuild module, desktop module, dev environment, hardening, backup and restore |
| `docs/decisions/` | One short record per decision: what was chosen, why, date |
| `docs/runbooks/` | Clean install of Windows 11 Pro and rebuild from the repo; the log of the first run |
| `config/` | Answer file, app lists, desktop and hardening settings, WSL settings, SSH configs and allowed public keys |
| `scripts/` | `Invoke-Rebuild.ps1` runs one step (checks by default, `-Apply` to change, `-Step All` checks everything); each step is a documented script in `scripts/steps/`; shared helpers in `scripts/modules/` |
| `tests/` | Pester tests, run by GitHub Actions on PowerShell 7 and Windows PowerShell 5.1 |

## Rules

- No secrets in this repo. BitLocker recovery keys, SSH private keys, Tailscale auth keys and passwords live in the password manager.
- Restoring onto a new laptop means rebuilding, not cloning: clean install, clone this repo, run the rebuild steps (decision 0002).
