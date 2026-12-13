# 0005: Clean install of Windows 11 Pro, rebuilt from scratch by scripts

Date: 2026-12-12
Status: accepted (supersedes the in-place upgrade in 0004; Windows 11 Pro itself stands)

## Decision

The laptop is wiped and Windows 11 Pro is installed clean, set up offline with a local account. Nothing is carried over: no files, no app settings, no WSL distro. Every app, setting and tweak afterwards is applied by PowerShell scripts in this repo, run from Windows Terminal, so the whole laptop is under version control. Hardening (including minimal telemetry) follows as scripts once the base install works.

The laptop's role at first is narrow: a Windows dev and test laptop for the vista-forge toolkit releases, VS Code with the toolkit's extensions (VistA Compass, VistA Atlas, M Language Tools), and VistA under WSL. Main development stays on the Linux Mint server.

App decisions for the old install are in `config/apps-decisions.json` (baseline-0 triage): 61 keep, 93 remove, 3 investigate. Only the essentials are reinstalled; the install list is `config/apps.json`. (Revised 2026-12-12: the triage file and baseline-0 were removed after the install, decision 0006; they remain in git history.)

Steps: `docs/runbooks/clean-install-windows-11.md` (since decision 0011: `docs/runbooks/new-machine.md`).

## Why

- The laptop has not been used for a year and holds nothing of value; the scan on 2026-12-12 found all git repos pushed and only replaceable files.
- 93 of 157 installed apps were to be removed, many of them long unsupported (QuickTime, Adobe CS4, Acrobat 9) or deeply hooked into the system (WindowBlinds, CCleaner). Uninstalling them leaves drivers, services, registry keys and folders behind.
- A clean start is the first real test of the rebuild path (decision 0002): anything the scripts miss shows up now.
- Hardening is simpler and more trustworthy on a machine whose every change came from the repo.

## Consequences

- WSL and VistA are rebuilt from setup scripts, not copied (consistent with the backup spec, which never backed them up).
- The retail Windows 10 Pro licence is activated (checked 2026-12-12), so Windows 11 Pro should activate from the digital licence on the same hardware; choose "I don't have a product key" during setup.
- Scripts must exist before or soon after the wipe: bootstrap (Git and repo), app install from the keep list, Windows Terminal and VS Code setup, WSL and VistA setup, vista-forge release install, then hardening.
- The old device must be removed from Tailscale, and its SSH keys revoked on GitHub and Mint, after the wipe.

## Options not taken

- In-place upgrade (0004 as revised): keeps the old software's leftovers, and every removal is a separate manual step.
- Exporting the WSL distro: carries an outdated, undocumented setup onto the new install.
