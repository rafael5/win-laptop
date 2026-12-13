# 0010: Hardening scope: an always-on dev laptop at home, reached remotely

Date: 2026-12-13
Status: accepted; revised 2026-12-13 (Ubuntu starting at boot moved to "Not doing"; BIOS power-on after a power cut left out; ASR block mode and PUA blocking brought forward, network protection left out)

## Context

The laptop is a development and test machine. It stays on at home and Rafael works on it remotely, through RustDesk and SSH over Tailscale. Theft is not a concern. What matters is that nobody else gets in over the network, and that the laptop stays reachable, even after an unattended restart.

The hardening spec planned more than that: theft protection, app control and an outbound firewall allow-list. Those cost upkeep and usability out of proportion to the risk on this machine.

## Decision

Keep hardening practical: easy measures that make a big difference, nothing that needs regular upkeep or gets in the way of development work.

**Kept:** week 1 of step Harden as applied (hardening spec, decision 0009), and SSH by key only from Tailscale addresses (step Ssh).

**To do, each one a small change Rafael approves:**

| Item | Why |
| --- | --- |
| RustDesk: direct IP access over Tailscale only, strong permanent password | RustDesk is the other way in besides SSH |
| Tailscale ACL: only Rafael's devices reach `dell-win11` | Who can reach the laptop at all |
| ASR rules from audit to block: all but the ransomware rule on 2026-12-13; that one after a week, as it can block new unsigned programs such as the toolkit | One value per rule; large gain for its cost |
| Defender blocks potentially unwanted apps (adware, bundled installers) | One value; was in audit mode |
| Never sleep on AC power; lid close on AC does nothing | Stays reachable (BIOS power-on after a power cut left out: the battery covers a power cut) |
| Windows Update and Defender automatic (the default), with active hours set | Patched without restarts during work |

**Not doing:**

| Item | Why not |
| --- | --- |
| BitLocker with a startup PIN | Theft protection only; and the PIN prompt after every restart would leave the laptop unreachable until someone types it |
| Firmware password, USB boot off | Theft protection only |
| App Control for Business | Heavy upkeep, needs signed scripts, blocks the unsigned vista-forge toolkit |
| Outbound firewall allow-list and block | Upkeep with every new tool; the inbound firewall and Tailscale cover the remote risk |
| Sysmon, weekly drift report | Only needed for the two above; run step Harden by hand now and then instead |
| Standard daily account | Claude Code, VS Code and WSL are per user; moving them costs more than it gains |
| Encrypted DNS, OneDrive uninstall | Little gain (OneDrive sync is already blocked) |
| Defender network protection | Can get in the way of WSL and development traffic; SmartScreen already checks downloads and sites |
| Ubuntu starts at boot, not at sign-in | The task would have to store the Windows password or use an S4U logon, in which WSL is unreliable. After an unattended restart, RustDesk (a service) and sshd on port 22 still answer; signing in once through RustDesk starts Ubuntu and port 2222 |

Firewall logging and the logging settings from week 1 stay on: they cost nothing and help when something goes wrong.

## Consequences

The hardening spec's "Not scripted yet" table is replaced by "Still to do" and "Not doing", both pointing here; the rest of the spec stays as the reference design. Any of the dropped items can come back with a new decision, for example if the laptop starts leaving the house.
