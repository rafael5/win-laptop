# Backup and restore spec

Dec 12, 2026 · Rafael Richards

## Summary

A replacement laptop is rebuilt, not cloned (decision 0002). A clean Windows install pulls this repo, the rebuild script reinstalls every app and setting from it, and personal data comes back from an encrypted backup on the Mint server. Three things together restore the laptop:

| Part | Holds | Lives in |
| --- | --- | --- |
| Repo (`rafael5/win-laptop`) | Specs, app lists, settings, policies, scripts | GitHub |
| Data backup | Documents and the Windows home folder | Encrypted restic repository on Mint, reached over Tailscale |
| Secrets | Backup password, recovery keys, account credentials | Password manager |

Code needs no backup of its own: every project is already on GitHub. Not set up yet.

## 1. Backup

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

The include and exclude lists will live in `config/backup/`.

**Schedule and retention**

- Daily, from Task Scheduler, when the laptop is on power and Mint is reachable over Tailscale; missed runs catch up at the next chance.
- Kept: 7 daily, 4 weekly, 12 monthly snapshots.
- Weekly integrity check of the backup repository, run on Mint.
- Each run's result is logged.

**Secrets:** the restic repository password is stored only in the password manager. Without it the backup can't be read.

**Gaps to decide later**

- One copy only: the backup exists only on Mint. A second, off-site copy (for example Mint replicating to cloud storage) would cover loss of Mint itself.
- WSL and VistA are not backed up. They are rebuilt from their setup scripts; any VistA data that can't be rebuilt needs its own backup.

## 2. Restore onto a new laptop

Goal: from a blank laptop to a working machine with your data, using only the repo, the backup and the password manager.

1. **Install and rebuild** with `docs/runbooks/clean-install-windows-11.md`: clean Windows install, clone the repo, run every rebuild step, new Tailscale device and SSH keys.
2. **Restore data** from the restic repository on Mint into the home folder.
3. **Check:** every rebuild step without `-Apply` shows only `[ok]`. Differences are fixed in the repo, not by hand.
4. **Retire the old laptop:** remove it from the tailnet, revoke its SSH keys and GitHub access, then wipe it.

## 3. Testing the restore

A backup that has never been restored is not a backup.

| Test | How often | Pass when |
| --- | --- | --- |
| Restore a sample folder from restic to a scratch location | Monthly | Files match the originals |
| Full rehearsal including data restore | Yearly | You could work on the rebuilt machine |
