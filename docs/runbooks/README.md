# Runbooks

How the laptop is built, changed and kept in its documented state. Every change to the laptop goes through one of these runbooks (decision 0011): if it isn't here, it isn't done.

## Which runbook

| Runbook | Covers | Rebuild step | Re-run when |
| --- | --- | --- | --- |
| [`new-machine.md`](new-machine.md) | A new or wiped laptop, from USB stick to the finished state, in order | all | Migrating to a new computer, or starting over |
| [`apps.md`](apps.md) | Installed apps; bundled Store apps removed | Apps | Adding or removing an app; after a new user account |
| [`remote-access.md`](remote-access.md) | Tailscale, RustDesk, the Tailscale access rules | (by hand) | New client device; RustDesk reinstalled or updated |
| [`updates.md`](updates.md) | Windows Update, active hours, Dell BIOS and drivers | Firmware | Monthly, or when Dell or Windows offers updates |
| [`desktop.md`](desktop.md) | Desktop look and behaviour | Desktop | A desktop setting drifted or should change |
| [`wsl-vista.md`](wsl-vista.md) | WSL, Ubuntu, VistA, the vista-forge toolkit, VS Code | Wsl, VistaForge | New toolkit release; WSL settings change |
| [`ssh.md`](ssh.md) | SSH into the laptop from the tailnet (Windows 22, Ubuntu 2222) | Ssh | A new machine needs SSH access; keys change |
| [`hardening.md`](hardening.md) | Security and privacy settings, power, Defender, firewall | Harden | After every Windows feature update; to re-harden at any time |
| [`health.md`](health.md) | The `pc-*` commands: health checks (remote access, security, exposure, updates, event logs, disk, performance, integrity, drift), and `pc-upgrade` and `pc-clean` | (none) | Weekly; when something feels off |

[`install-log-2026-12.md`](install-log-2026-12.md) is the record of the first install (2026-12-12) and why each runbook says what it says. After the install, git history is the record.

## How to run a step

1. Open Windows Terminal **as administrator** (PowerShell 5.1 or 7; the runner always runs steps in 5.1). Never elevate from a script. Two exceptions: Desktop and VistaForge run in a normal window, and Apps needs one more `-Apply` in a normal window (`apps.md`). Instead of an admin window, `sudo` runs one step as administrator from a normal one (`hardening.md`, sudo).
2. In every new window, first run this line. Windows blocks scripts by default; it allows them for this window only and gets the latest repo:

   ```powershell
   Set-Location "$HOME\git\rafael5\win-laptop"; Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force; git pull
   ```

3. Check, apply, check:

   ```powershell
   .\scripts\Invoke-Rebuild.ps1 -Step <Name>          # nothing changes: [ok] or what -Apply would do
   .\scripts\Invoke-Rebuild.ps1 -Step <Name> -Apply   # changes only what differs
   .\scripts\Invoke-Rebuild.ps1 -Step <Name>          # every line should be [ok]
   ```

Every step only does what is missing, so a step that failed or was interrupted is fixed by fixing the cause and running its `-Apply` again. Each step's script (`scripts/steps/<Name>.ps1`) explains at its top what it does and why. Steps can be re-run at any time, in any order, once their prerequisites are met.

## How to change the laptop (decision 0011)

1. **Change the repo first.** A setting: edit its file in `config/`. A new behaviour: change the step's script. Something no script can do: write it as a by-hand step in the component's runbook.
2. **Check:** run the step without `-Apply`. Only the lines you meant to change should be `[change]`. For hardening, save this output first (it holds the old values; see `hardening.md`).
3. **Apply** in an admin window, then **check again**: all `[ok]`.
4. **Update the docs in the same commit:** the component runbook, the spec, and a new decision in `docs/decisions/` for a new choice. Commit and push.

Never change a setting on the laptop by hand and leave it out of the repo: the next check reports it as drift, and a rebuild loses it.

## Routine

| When | Do |
| --- | --- |
| Weekly | `sudo pc-health` (`health.md`): state of the laptop, then the drift check below |
| After a Windows feature update | `pc-drift`, or `.\scripts\Invoke-Rebuild.ps1 -Step All` (checks only). Re-apply any step that shows `[change]` |
| Monthly | `sudo pc-upgrade -Apply` for the apps, then `winget upgrade --all` in a normal window for the per-user apps (then open a new SSH session: `ssh.md`, section 5), `pc-updates` then Windows and Dell updates (`updates.md`), `pc-integrity`; `pc-clean` when space is short (`health.md`) |
| Open | Citrix Workspace trimmed (decision 0024), as of 2026-12-21: Zoom plugin removed; still to do: remove the Teams plugin and its two packages (`apps.md`, By hand, once), apply step Harden (HRD-T36 to T39, HRD-S34 to S38, `hardening.md`), restart, open the VA desktop once |
| Open | The ransomware ASR rule (HRD-A10): it flagged the toolkit, so it stays in audit until a choice is made (`hardening.md`, "Review the ASR audit log") |
