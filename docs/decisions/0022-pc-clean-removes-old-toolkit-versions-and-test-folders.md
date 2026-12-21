# 0022: pc-clean removes old toolkit versions and old release-test folders

Date: 2026-12-21
Status: accepted (widens what `pc-clean` deletes in decision 0013). First filed as 0021, the same number as the `pc-upgrade` rename made the same day; renumbered 0022.

## Context

The laptop tests vista-forge toolkit releases written on the Mint server. On 2026-12-21 a look at what would need backing up found that every release leaves things behind: the toolkit's installer keeps each older version (three on Windows, one in Ubuntu), and each release test leaves a `vf-<version>` folder in the home folder with the release zip, its unpacked copy and the run's output. Together they were about 10 GB, all of it replaceable. They were deleted by hand that day, with walk-through output that does not come back by itself.

Decision 0013 kept `pc-clean` to two temp folders and left the home folder and Ubuntu to a person.

## Decision

`pc-clean` also lists, and with `-Apply` deletes:

- **Old toolkit versions on Windows:** the numbered folders under `%LOCALAPPDATA%\vista-forge-toolkit` other than the one on the user Path.
- **Old toolkit versions in Ubuntu:** the numbered folders under `~/vista-forge-toolkit` other than the one the link `current` points to. Only when Ubuntu already runs.
- **Release-test folders:** folders named `vf-*` in the home folder in which nothing was written for `cleanTempDays` days (7).

## Why

- These come back with every release, and which ones are old can be read from the laptop: the Path and the link say which version is in use.
- If the version in use can't be told (no toolkit entry on the Path, or more than one; no `current` link), nothing is deleted.
- A test in progress can't be told from a finished one, so the test folders get the same age rule as temp files, and the same setting: one number fewer to keep.
- Other folders in the home folder (walk-through output such as `vista-patches`) are not matched by name: a real project could carry the same name one day. They stay a by-hand step (`wsl-vista.md`).

## Consequences

- `pc-clean -Apply` now deletes in the home folder and in Ubuntu, by these fixed names only. Its header, the spec and the runbook say so.
- A `vf-*` folder worth keeping must be renamed or moved.
- If the release tests later clean up after themselves, the test-folder part does nothing and can be removed.
