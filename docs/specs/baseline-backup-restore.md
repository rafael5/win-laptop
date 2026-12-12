# Baseline, backup and restore spec

Dec 12, 2026 · Rafael Richards

## Summary

A replacement laptop is rebuilt, not cloned. A clean Windows install pulls this repo, the hardening script reinstalls every app and setting from it, and personal data comes back from an encrypted backup on the Mint server. Three things together restore the laptop:

| Part | Holds | Lives in |
| --- | --- | --- |
| Repo (`rafael5/win-laptop`) | Specs, app lists, settings, policies, scripts, inventory baselines | GitHub |
| Data backup | Documents and the Windows home folder | Encrypted restic repository on Mint, reached over Tailscale |
| Secrets | Backup password, recovery keys, account credentials | Password manager |

Code needs no backup of its own: every project is already on GitHub.

## 1. Baseline the current laptop

Goal: a complete, machine-readable record of what is on the laptop today, committed to the repo before any hardening, so every app is either kept on purpose or removed on purpose.

**What the baseline captures**

| Item | Source |
| --- | --- |
| Apps installed through winget | winget's export list |
| Apps installed any other way | The Windows uninstall registry entries: name, version, publisher, install location |
| Microsoft Store and built-in apps | The installed app package list |
| Windows optional features and capabilities | Their enabled/disabled state |
| WSL distros | Name, version, default distro |
| VS Code extensions | Extension IDs and versions, for Windows and WSL sides |
| Browser extensions | Extension names and IDs per browser profile |
| Services and scheduled tasks not from Microsoft | Name, start mode, command |
| Startup items | Run keys and startup folders |
| PATH and user environment variables | Names and values (values checked for secrets before commit) |
| Drivers and firmware | Versions, for reference only |
| Windows settings | The hardening script's first Audit report |

**Process**

1. Run the inventory module in read-only mode; it writes `config/inventory/baseline-0/` and a readable summary in `reports/`.
2. Review every app and mark it **keep**, **remove** or **investigate**.
3. Kept apps go into `config/apps.*` (the install list the script uses); removals go into the remove list.
4. Commit the baseline and the decisions. This is the starting point for the hardening rollout.
5. The weekly Audit run repeats the inventory and reports anything installed or removed since the last commit.

## 2. Backup

Goal: daily, encrypted, versioned backups of personal data to Mint, which the laptop can add to but never delete.

**Tool: restic.** It encrypts on the laptop before sending, keeps deduplicated snapshots, runs on both Windows and Linux, and can restore single files or everything.

**Server side (Mint):** restic's REST server in append-only mode, listening only on the Tailscale address. Append-only means a compromised laptop can't delete or overwrite old snapshots. Pruning old snapshots runs on Mint, never from the laptop.

**What is backed up**

| Included | Excluded |
| --- | --- |
| Documents | Caches, temp folders, browser caches |
| The Windows home folder (Desktop, Pictures, other user folders) | Downloads |
| | Build output and dependency folders (`node_modules`, `bin`, `obj`) |
| | Anything already on GitHub |
| | The WSL disk image (see gaps below) |

The include and exclude lists live in `config/backup/`.

**Schedule and retention**

- Daily, from Task Scheduler, when the laptop is on power and Mint is reachable over Tailscale; missed runs catch up at the next chance.
- Kept: 7 daily, 4 weekly, 12 monthly snapshots.
- Weekly integrity check of the backup repository, run on Mint.
- Each run's result is logged; the weekly Audit report flags a backup older than 3 days.

**Secrets:** the restic repository password is stored only in the password manager. Without it the backup can't be read.

**Gaps to decide later**

- One copy only: the backup exists only on Mint. A second, off-site copy (for example Mint replicating to cloud storage) would cover loss of Mint itself.
- WSL and VistA are not backed up. They are rebuilt from their setup scripts; any VistA data that can't be rebuilt needs its own backup.

## 3. Restore onto a new laptop

Goal: from a blank laptop to a working, hardened machine with your data, using only the repo, the backup and the password manager.

1. **Install Windows** from Microsoft's media, set up offline with a local account.
2. **Install Git** with winget and clone the repo over HTTPS to `$HOME\git\rafael5\win-laptop` (decision 0003).
3. **Run Apply** with the firewall and app control in learning mode. It reinstalls every app on the keep list and applies all settings and policies.
4. **Join Tailscale** as a new device. Generate new SSH keys for this laptop and add them to GitHub and Mint; old keys are never copied across.
5. **Install WSL and Ubuntu 24.04**, then run the Linux-side setup from the dev environment spec. Clone projects from GitHub into `~/git/<owner>/<repo>`.
6. **Restore data** from the restic repository on Mint into the home folder.
7. **Run Audit and compare the inventory** with the latest committed baseline. A clean diff means the restore is complete; differences are fixed in the repo, not by hand.
8. **Enforce** the firewall and app control once everything works (hardening spec rollout).
9. **Retire the old laptop:** remove it from the tailnet, revoke its SSH keys and GitHub access, then wipe it.

The step-by-step version lives in `docs/runbooks/restore-new-laptop.md`.

## 4. Testing the restore

A backup that has never been restored is not a backup.

| Test | How often | Pass when |
| --- | --- | --- |
| Restore a sample folder from restic to a scratch location | Monthly | Files match the originals |
| Rebuild from the repo in a virtual machine (steps 1–3 and 7) | Every 6 months, and after big repo changes | Audit shows no unexpected differences |
| Full rehearsal including data restore | Yearly | You could work on the rebuilt machine |

## 5. Repo additions

| Path | Holds |
| --- | --- |
| `config/inventory/` | Baseline snapshots (`baseline-0/` first, then dated) |
| `config/apps.*` | Apps to install, by winget ID, with any not in winget listed with their source |
| `config/backup/` | restic include and exclude lists, schedule, retention |
| `docs/runbooks/restore-new-laptop.md` | Step-by-step restore |
| `docs/runbooks/test-restore.md` | How to run each restore test |
| `docs/decisions/0002-restore-by-rebuild.md` | Why rebuild instead of disk imaging |
