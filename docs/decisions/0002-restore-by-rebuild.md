# 0002: Restore a laptop by rebuilding from the repo, not by disk image

Date: 2026-12-12
Status: accepted

## Decision

A replacement laptop is built from a clean Windows install, with apps and configuration reinstalled from this repo and personal data restored from an encrypted restic backup on the Mint server over Tailscale. No full disk images are kept.

## Why

- The rebuild proves the repo really describes the laptop; anything missing shows up and gets added.
- A disk image would copy hidden problems, leftover software and old secrets onto the new machine.
- A new laptop gets new SSH keys and device identities, instead of cloned ones.

## Consequences

- Every app and setting must be in the repo, or it won't come back.
- Restores take longer than imaging, so they are rehearsed regularly (see the baseline, backup and restore spec).
- Data that can't be rebuilt must be in the restic backup.
