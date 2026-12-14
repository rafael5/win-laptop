# 0012: Read-only health checks, as commands on the Path

Date: 2026-12-14
Status: accepted (revised by decision 0013: a second set was added, and two of its commands change the laptop with `-Apply`)

## Context

The rebuild steps check that the laptop matches the repo, but only for settings, only from the repo folder, and mostly as administrator. Nothing looked at the laptop's state: whether Defender is running and current, whether a disk logged errors, whether updates are waiting, whether remote access is about to drop, or whether something new is listening or starting. The laptop is always on and used remotely, so problems are not noticed by sitting in front of it.

## Decision

- **Seven commands:** `pc-health` (all of them), `pc-remote`, `pc-security`, `pc-exposure`, `pc-updates`, `pc-events`, `pc-drift` (the existing `Invoke-Rebuild.ps1 -Step All`). Spec: `docs/specs/health-checks.md`; runbook: `docs/runbooks/health.md`.
- **They only check.** No `-Apply`: fixes stay in the rebuild steps and runbooks.
- **`bin/` on the user Path** holds one-line `.cmd` files that run the scripts in `scripts/health/` in Windows PowerShell 5.1. The Path entry is a by-hand step in the runbook.
- **What is expected lives in the repo:** `config/health/settings.json` lists the administrators, users, listening programs, startup entries, tasks and services found on 2026-12-14, each with what it is, and the thresholds.

## Why

- `.cmd` files rather than scripts on the Path: Windows PowerShell 5.1 blocks scripts by default here, and SSH sessions open in 5.1; a `.cmd` runs the same from cmd, 5.1, 7 and SSH with no policy change on the machine.
- 5.1 rather than 7: it is always there, the rebuild steps already run in it, and PowerShell 7 here is the Store package, which sshd can't start reliably.
- Read-only keeps the checks safe to run at any time, by anyone, over SSH, and keeps rule 8 (every change through a runbook) intact.
- Expected lists turn "is anything odd?" into a diff: a new administrator or listening program shows up as one line instead of needing someone to remember what was there before.
- A user Path entry needs no admin and no script: one line by hand (CLAUDE.md rule 6).

## Consequences

- Installing an app that adds a service, startup entry or task makes `pc-exposure` warn until the list is brought up to date: that is the point, and the upkeep.
- `pc-exposure` sees the ordinary ways software adds itself, not a deliberate hiding place (limits in the spec).
- A second set (disk, performance, integrity, update and clean-up commands) was proposed and left out until this set has been used for a while.
- A new machine needs the Path step (`new-machine.md`, section 6), and its expected lists checked against what `pc-exposure` reports there.
