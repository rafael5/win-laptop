# 0013: Disk, performance and integrity checks; two maintenance commands that change the laptop

Date: 2026-12-14
Status: accepted (revises "They only check" in decision 0012 for two commands); revised by 0021: `pc-update` is now `pc-upgrade` (`Upgrade.ps1`); revised by 0022: it no longer opens Windows Update

## Context

Decision 0012 built seven read-only commands and left a second set out until the first had been used. Rafael asked for the second set the same day: the first set says nothing about the disk, performance or Windows' own files, and updating apps and freeing space were still typed from the runbook by hand.

## Decision

- **Three more checks**, read-only like the first seven: `pc-disk`, `pc-perf`, `pc-integrity`. `pc-health` runs Disk and Perf; Integrity takes 5 to 15 minutes and needs administrator, so it is run on its own, monthly.
- **Two maintenance commands that change the laptop**, `pc-update` and `pc-clean`, built like the rebuild steps: without `-Apply` they only list what they would do; `-Apply` needs an administrator window and is never run by `pc-health`.
  - `pc-update -Apply`: `winget upgrade --all`, Defender signatures, opens Windows Update.
  - `pc-clean -Apply`: deletes temp files older than `cleanTempDays`, the Delivery Optimization cache, and superseded Windows components.
- **A test keeps it to those two:** no other script in `scripts/health/` may have `-Apply`.

## Why

- Updating and cleaning are routine and the commands were already in the runbook; a command that first shows what it will do is safer than typing them.
- The same check-then-`-Apply` shape as the rebuild steps means nothing new to learn, and nothing changes without the word `-Apply` in an administrator window.
- `pc-clean` deletes for good, so it is narrow on purpose: two temp folders by fixed path, only files older than a week, links never followed (tested), no `/ResetBase`. The Recycle Bin, Downloads, `Windows.old` and Ubuntu are left to a person.
- `pc-update` leaves out Windows Update (no supported command line, `updates.md`), Dell firmware (step Firmware suspends BitLocker and wants a restart) and Ubuntu (VistA runs there; a full upgrade deserves someone watching).

## Consequences

- The health commands are no longer all read-only: the headers of `Update.ps1` and `Clean.ps1`, the spec and the runbook say so first thing.
- `updates.md` now points to `pc-update` for apps.
- The battery check found the battery at 39% of its design capacity on the first run; `batteryMinPercent` (50) is left as it is, so the line stays a warning until the battery is replaced or the threshold is lowered on purpose.
