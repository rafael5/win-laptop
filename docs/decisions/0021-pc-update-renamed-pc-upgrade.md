# 0021: pc-update renamed pc-upgrade

Date: 2026-12-21
Status: accepted (revises the command name in decision 0013)

## Context

Two commands were one letter apart: `pc-updates`, a read-only health check (what is waiting to be updated, is a restart due), and `pc-update`, the maintenance command that upgrades the apps with `-Apply`. Rafael found them confusingly similar. The one that changes the laptop had the shorter, easier-to-mistype name.

## Decision

- `pc-update` is renamed `pc-upgrade`; its script `scripts/health/Update.ps1` is renamed `Upgrade.ps1`. What it does is unchanged.
- `pc-updates` keeps its name.
- The old name is removed, not kept as an alias.

## Why

- The same split as `apt update` (look) and `apt upgrade` (do), known from the Linux Mint server, and the command runs `winget upgrade --all`.
- `pc-apps-update` was considered: it says less than the command does (it also updates Defender's signatures and opens Windows Update), breaks the one-word `pc-<name>` pattern, and still has "update" in it. Merging the two commands into one was considered and left: it would change how `pc-health` runs the check and give a health check an `-Apply` (decision 0013).
- No alias: two names for one command is the kind of confusion this removes.

## Consequences

- `pc-update` no longer exists; type `pc-upgrade`. `bin/` is on the Path, so the new name works at once.
- Decisions 0013, 0019 and 0020 still say `pc-update`, as written at the time.
