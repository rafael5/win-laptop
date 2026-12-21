# 0023: pc-upgrade no longer opens Windows Update

Date: 2026-12-21
Status: accepted (revises decision 0013: `pc-upgrade -Apply` opened Settings > Windows Update). First filed as 0022, the same number as the `pc-clean` decision made the same day; renumbered 0023 on 2026-12-21.

## Context

`pc-upgrade -Apply` upgraded the apps, updated Defender's signatures and then opened Settings > Windows Update, because Microsoft supports no command-line installer for Windows updates on an unmanaged PC. Rafael found the window unwanted: he expected Windows Update to be the business of `pc-updates`.

## Decision

- `pc-upgrade -Apply` does apps and Defender only; it opens no window.
- Its check prints one `[by hand]` line pointing to `pc-updates`, which already lists what Windows Update offers and whether a restart is due.
- Windows Update is opened by hand when `pc-updates` shows something (`updates.md`).

## Why

- Windows Update installs on its own; the part left to a person is the restart, which `pc-updates` reports.
- A Settings window opening on the laptop's desktop is unwanted over SSH or RustDesk, the usual way the laptop is used (decision 0010).
- One command, one job: `pc-upgrade` upgrades what can be upgraded from the command line; `pc-updates` reports.

## Consequences

- Nothing opens Windows Update for you; run `pc-updates` after `pc-upgrade` (monthly routine, `health.md`).
