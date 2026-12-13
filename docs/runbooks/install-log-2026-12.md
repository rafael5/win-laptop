# Install log: clean install of 2026-12-12

What happened on the first run of `clean-install-windows-11.md` (Dell Latitude 5320, Windows 11 Pro 26H2, build 26300), and what is still to do. Each problem below is now handled by the runbook or a script; this file is the record of why.

The runbook was reordered on 2026-12-13 (decision 0008), so step numbers below are the current ones.

## Status

| Step | State |
| --- | --- |
| 1 to 4 | Done 2026-12-12 (Windows Update still to finish) |
| 5.1 Apps, 5.3 Firmware, 5.5 Wsl, 5.6 VistaForge | Done 2026-12-12 |
| 5.2 Tailscale and RustDesk | Done 2026-12-13: Tailscale (`dell-win11`); RustDesk direct IP access, permanent password, IP whitelist of the Tailscale ranges, firewall rule narrowed by step Harden; phone connects by Tailscale address |
| 5.4 Desktop | Done 2026-12-12; theme changed to light on 2026-12-13 (DSK-05a, DSK-05b) |
| 5.7 Ssh | Done 2026-12-13; tested from minty on both ports |
| 5.8 By hand | Widgets done 2026-12-13; the rest to do |
| 5.9 Harden | Done 2026-12-13 (week 1 plus 33 services, decision 0009; later the same day the RustDesk firewall rule and HRD-P12, HRD-P13 for power, decision 0010, all `[ok]`); after the restart all 104 checks `[ok]`, WSL, VS Code, Tailscale and Git work, SSH from minty works on both ports. The check before `-Apply` was overwritten and rebuilt from the session log into `harden-before.txt` on the Desktop. Next: review firewall and ASR logs after 1 to 2 weeks (hardening spec) |
| 6 Afterwards | To do |

## What happened

**USB stick.** The Media Creation Tool failed with 0x80070057-0xA001B until the stick was wiped (`Clear-Disk`, one FAT32 MBR partition).

**Secure Boot.** Turning it on started automatic device encryption on C: with no key protectors, so there was no recovery key; the wipe removed it.

**Account (step 2.4).** Setup ignored the answer file and made us sign in with a Microsoft account, whose profile folder was named `C:\Users\rmric`. The local admin `rafael` was created from that account, and the Microsoft account removed afterwards.

**Apps.** Done as `rafael`. Claude Code and VS Code install per user.

**Firmware.** The scan found 8 Dell driver and app updates and no BIOS update (BIOS 1.54.0 was current); applied, then restarted.

**Desktop.** Most settings already matched; `-Apply` set dark mode (DSK-05a, DSK-05b). The widgets policy (then DSK-06a, `HKLM\SOFTWARE\Policies\Microsoft\Dsh` `AllowNewsAndInterests`) failed with "Attempted to perform an unauthorized operation" even as administrator, likely blocked by the User Choice Protection Driver; it became a by-hand gpedit step. Later, dark mode was found switched back to light, cause unknown.

**Wsl.** The first VistA setup was cut off while VistA was starting (the build container stopped with exit code 137, out of memory); running the `-Apply` line again finished it.

**VistaForge.** Toolkit 0.1.18.

**RustDesk (2026-12-13).** The installer's firewall rule let RustDesk in from any address, and direct IP access was off, so connections went through RustDesk's public relay. With the IP whitelist on, the phone got "Login Error: your IP is blocked by the peer": it connected by RustDesk ID, through the relay, from its public address. Typing the laptop's Tailscale address (100.70.87.68) in the ID box works.

**Tailscale ACL (2026-12-13).** Checked, no change: your own devices (`autogroup:member`) reach every device on every port; users a machine is shared with (`autogroup:shared`, the Certo demo testers) reach only `tcp:8444`, and only minty is shared, so they cannot reach the laptop.

**Ssh (2026-12-13).**
1. minty's public key came over by Taildrop. Fetching it over SSH failed: Tailscale SSH isn't on for minty. minty is reached through RustDesk, which can't paste into it, so every command there was typed by hand.
2. The first `-Apply` set up Windows but failed in Ubuntu: "Could not execute systemctl", `openssh-server` half-configured. Installing the package started sshd on port 22, which Windows sshd already held, since Ubuntu shares the laptop's ports in mirrored networking. Fixed: port 2222 is written first, and the package's own start is held back during install.
3. From minty, `ssh rafael@dell-win11` hung, and `ssh rafael@100.70.87.68` was refused ("not listed in AllowUsers"). Windows sshd doesn't apply `AllowUsers rafael@100.64.0.0/10`; both configs now say `AllowUsers rafael`, and the address limit is in the firewall only, which now also allows Tailscale's IPv6 range.
4. `ssh rafael@dell-win11` still hung: on minty the bare name resolved to the laptop's home Wi-Fi address, which the firewall drops. `dell-win11.warg-torino.ts.net` worked on both ports; minty's `~/.ssh/config` now maps `dell-win11` to it.
5. Ubuntu's sshd answers only while Ubuntu runs, so the task `Start Ubuntu` was added (now part of step Wsl). Not yet tested across a sign-out.
