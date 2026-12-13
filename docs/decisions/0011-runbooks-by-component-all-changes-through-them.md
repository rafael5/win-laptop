# 0011: Runbooks by component; every change to the laptop goes through them

Date: 2026-12-13
Status: accepted (revises the runbook layout of decision 0008)

## Context

`clean-install-windows-11.md` was one long procedure, numbered for a first install. Re-running one part later (re-harden, add an SSH key, change RustDesk) meant finding it inside the install order, and by-hand settings made after the install (RustDesk, the Tailscale rules, active hours) had no obvious home. The laptop is now in daily use and will also be moved to new hardware one day.

## Decision

**Layout.** `docs/runbooks/` holds:

| File | Holds |
| --- | --- |
| `README.md` | Which runbook covers what, how to run a step, how to change the laptop, routine checks |
| `new-machine.md` | Clean install and bootstrap, then the component runbooks in order: the path for a migration |
| `apps.md`, `remote-access.md`, `updates.md`, `desktop.md`, `wsl-vista.md`, `ssh.md`, `hardening.md` | One component each: config, prerequisites, how to run and re-run it, by-hand parts, how to change it, undo, troubleshooting, lessons |
| `install-log-2026-12.md` | The record of the first install and its Status table |

Each component runbook can be followed on its own at any time; the rebuild steps behind them only change what differs.

**Change process.** Every change to the laptop goes through the repo and a runbook: change `config/` or a script (or write a by-hand step into the component's runbook), check, apply, check again, and update the runbook, spec and, for a new choice, a decision, in the same commit. Nothing is changed on the laptop by hand without being recorded. CLAUDE.md rule 8 says the same for Claude Code.

## Why

- Re-running one part is the common case now; a component runbook is found by name and holds everything about that part.
- A migration needs the same parts in a fixed order: `new-machine.md` gives the order and links each part, without repeating it.
- Drift is caught by the steps' checks only if the repo holds the wanted state, so changes made outside the repo are not allowed.

## Consequences

- `clean-install-windows-11.md` is gone; decisions 0005 and 0008 keep their old link as history, with a note pointing here.
- A new rebuild step gets a component runbook (or a section in one), a row in the runbooks README and a place in `new-machine.md`.
- After the install log's Status table is done, git history is the record of changes.
