# Install log: clean install of 2026-12-12

What happened on the first install (Dell Latitude 5320, Windows 11 Pro 26H2, build 26300), and what is still to do. Each problem below is now handled by a runbook or a script; this file is the record of why. Once the Status table is all done, git history is the record of later changes (decision 0011).

The runbooks were split by component on 2026-12-13 (decision 0011); the table uses the new names.

## Status

| Part | State |
| --- | --- |
| `new-machine.md` 1 to 4 | Done 2026-12-12. Windows Update finished 2026-12-13 (nothing left to install) |
| `apps.md` | Done 2026-12-12 |
| `remote-access.md` | Done 2026-12-13: Tailscale (`dell-win11`); access rules checked; RustDesk direct IP access, permanent password, IP whitelist; phone and Mac connect by Tailscale address |
| `updates.md` | Firmware done 2026-12-12. Active hours 07:00 to 01:00 set by hand 2026-12-13 |
| `desktop.md` | Step done 2026-12-12; light mode since 2026-12-13. By hand, all done 2026-12-13: widgets, folder toolbars, Terminal default profile, StartAllBack, XMeters |
| `wsl-vista.md` | Done: Wsl and VistaForge 2026-12-12; VS Code sync on, toolkit extensions (m-vscode, vista-atlas, vista-compass) in Windows and in WSL, 2026-12-13 |
| `ssh.md` | Done 2026-12-13; tested from minty on both ports |
| `hardening.md` | Done 2026-12-13, all `[ok]` after the restart. Same day: RustDesk firewall rule, AC power (HRD-P12, P13); ASR to block except ransomware, PUA blocking (HRD-P14), all `[ok]`. Checked again after the Windows Update restart of 2026-12-13: all `[ok]`, RustDesk and SSH work. Ransomware rule: reviewed 2026-12-21, it flagged the toolkit, so it stays in audit (`hardening.md`) |
| `new-machine.md` 6 Finish | New outgoing SSH keys done 2026-12-13 (`ssh.md` section 4): Windows and Ubuntu reach minty, Ubuntu reaches GitHub; old laptop key removed from minty and GitHub. Final `-Step All` (admin): every line `[ok]` |

## What happened

**USB stick.** The Media Creation Tool failed with 0x80070057-0xA001B until the stick was wiped (`Clear-Disk`, one FAT32 MBR partition).

**Secure Boot.** Turning it on started automatic device encryption on C: with no key protectors, so there was no recovery key; the wipe removed it.

**Account.** Setup ignored the answer file and made us sign in with a Microsoft account, whose profile folder was named `C:\Users\rmric`. The local admin `rafael` was created from that account, and the Microsoft account removed afterwards.

**Apps.** Done as `rafael`. Claude Code and VS Code install per user.

**Firmware.** The scan found 8 Dell driver and app updates and no BIOS update (BIOS 1.54.0 was current); applied, then restarted.

**Desktop.** Most settings already matched; `-Apply` set dark mode. The widgets policy (then DSK-06a, `HKLM\SOFTWARE\Policies\Microsoft\Dsh` `AllowNewsAndInterests`) failed with "Attempted to perform an unauthorized operation" even as administrator, likely blocked by the User Choice Protection Driver; it became a by-hand gpedit step. Dark mode was later found switched back to light; on 2026-12-13 light was chosen, and DSK-05a and DSK-05b now ask for it.

**Wsl.** The first VistA setup was cut off while VistA was starting (the build container stopped with exit code 137, out of memory); running the `-Apply` line again finished it.

**VistaForge.** Toolkit 0.1.18.

**Ssh (2026-12-13).**
1. minty's public key came over by Taildrop. Fetching it over SSH failed: Tailscale SSH isn't on for minty. minty is reached through RustDesk, which can't paste into it, so every command there was typed by hand.
2. The first `-Apply` set up Windows but failed in Ubuntu: "Could not execute systemctl", `openssh-server` half-configured. Installing the package started sshd on port 22, which Windows sshd already held, since Ubuntu shares the laptop's ports in mirrored networking. Fixed: port 2222 is written first, and the package's own start is held back during install.
3. From minty, `ssh rafael@dell-win11` hung, and `ssh rafael@100.70.87.68` was refused ("not listed in AllowUsers"). Windows sshd doesn't apply `AllowUsers rafael@100.64.0.0/10`; both configs now say `AllowUsers rafael`, and the address limit is in the firewall only, which now also allows Tailscale's IPv6 range.
4. `ssh rafael@dell-win11` still hung: on minty the bare name resolved to the laptop's home Wi-Fi address, which the firewall drops. `dell-win11.warg-torino.ts.net` worked on both ports; minty's `~/.ssh/config` now maps `dell-win11` to it.
5. Ubuntu's sshd answers only while Ubuntu runs, so the task `Start Ubuntu` was added (now part of step Wsl). After the hardening restart, port 2222 answered once signed in.

**Harden (2026-12-13).** The check before `-Apply` was overwritten and rebuilt from the session log into `harden-before.txt` on the Desktop (the runbook now saves a dated file). After the restart all checks were `[ok]`; WSL, VS Code, Tailscale, Git and SSH from minty on both ports worked. The scope was then cut to what is practical for an always-on home laptop (decision 0010).

**RustDesk (2026-12-13).** The installer's firewall rule let RustDesk in from any address, and direct IP access was off, so connections went through RustDesk's public relay. With the IP whitelist on, the phone got "Login Error: your IP is blocked by the peer": it connected by RustDesk ID, through the relay, from its public address. Typing the laptop's Tailscale address (100.70.87.68) in the ID box works, from the phone and the Mac.

**After the Windows Update restart (2026-12-13, 16:50).** Harden check all `[ok]`; Defender and firewall as before; the LSASS rule blocked `svchost.exe` once at boot (the same harmless event, now in block mode). One RustDesk session from the phone at 17:07 showed a frozen lock screen and dropped after 15 seconds: a connection timeout in the server log, not a hardening setting. Later sessions worked, also at the lock screen; closed as a one-off. SSH from minty works on both ports. Windows had signed `rafael` in again by itself and locked, so the task `Start Ubuntu` ran at 16:50 and Ubuntu was up without a sign-in (`updates.md`).

**Tailscale access rules (2026-12-13).** Checked, no change: own devices (`autogroup:member`) reach every device on every port; users a machine is shared with (`autogroup:shared`, the Certo demo testers) reach only `tcp:8444`, and only minty is shared, so they cannot reach the laptop.

**Defender (2026-12-13).** One ASR audit event since the morning (`svchost.exe` reading `lsass.exe` at boot, harmless); PUA protection found in audit mode. Real-time protection, Tamper Protection and all firewall profiles on; home Wi-Fi is a Public network.

**PowerShell 7 blocked (2026-12-15).** From about 16:00 `pwsh` failed on the desktop with "Access is denied", so the Oh My Posh prompt never showed. An SSH session from minty with `pwsh` still running in it held the Store package's container; stopped with `sudo taskkill /F /T` on its shell, after which `pwsh` and the prompt worked (`ssh.md`, lessons of 2026-12-15).
