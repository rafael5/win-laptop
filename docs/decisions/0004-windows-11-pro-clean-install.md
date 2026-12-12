# 0004: The laptop runs Windows 11 Pro (in-place upgrade)

Date: 2026-12-12
Status: accepted (revised 2026-12-12: in-place upgrade instead of clean install; method superseded 2026-12-12 by 0005: clean install, rebuilt from scratch)

## Decision

The laptop moves to Windows 11 Pro by an in-place upgrade from Windows 10 Pro, keeping installed apps, files and settings. It uses the laptop's existing licence at no cost. Unsupported software flagged in baseline-0 is uninstalled before the upgrade; extras are removed afterwards by the hardening scripts. Steps were in `docs/runbooks/upgrade-to-windows-11.md` (removed 2026-12-12; see 0005 and `docs/runbooks/clean-install-windows-11.md`).

A clean install remains the restore path for a replacement laptop (baseline, backup and restore spec).

## Why

- The vista-forge toolkit's users are on Windows laptops, so the developer's own laptop should be Windows too.
- Windows 10 22H2 is past mainstream support (security updates only through ESU to 2027-10-12), and the baseline showed the laptop far behind on updates.
- An in-place upgrade keeps the working setup and avoids reinstalling apps; the hardening runs afterwards either way.

## Options not taken

- Windows 11 Enterprise LTSC: the most minimal official edition, but sold only through volume licensing to organizations.
- Modified images such as tiny11: unknown changes and possible update breakage; incompatible with an audited setup.
- Linux Mint on the laptop with Windows in a VM: best for control, but the toolkit's audience is on Windows.
- Hardening Windows 10 in place: security updates end 2027-10-12, and WSL mirrored networking needs Windows 11.
- Clean install now: a fresh start and a restore test, but every app must be reinstalled.
