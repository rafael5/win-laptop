# Dev setup: Linux Mint server and Windows laptop with WSL, plus Mac and Pixel remote access

Dec 12, 2026 · @rafael richards

## Overview

Two machines do real development: the always-on Linux Mint server, and the Windows laptop through WSL2 Ubuntu 24.04, which also runs VistA. All code and master documents live on GitHub, so both are equal peers and neither is the source of truth. The Mac M1 laptop and the Pixel 8 are for remote access only (SSH and RustDesk). Every device joins one Tailscale tailnet; nothing is exposed to the internet.

The Windows laptop starts as a travel machine for reaching Mint. If its tooling proves productive it can become your main dev machine with no change to this setup.

```mermaid
flowchart LR
  Mac["Mac M1 laptop<br/>SSH, mosh, RustDesk<br/>remote access only"]
  Pixel["Pixel 8<br/>Termux, RustDesk, Claude app"]
  subgraph Mint[Linux Mint server]
    MC["Claude Code in tmux<br/>Remote Control on"]
    MA["Always on<br/>Tailscale SSH, RustDesk"]
  end
  GH[("GitHub<br/>all code and master docs")]
  subgraph Win[Windows laptop]
    WSL["WSL2 Ubuntu 24.04<br/>dev, VistA, sshd :2222"]
    NAT["Native Windows<br/>release tests, SSH :22"]
  end
  Mac -- tailnet --> Mint
  Mac -- tailnet --> Win
  Pixel -- tailnet --> Mint
  Pixel -- tailnet --> Win
  Win -- client of Mint --> Mint
  Mint <-- push, pull --> GH
  Win <-- push, pull --> GH
```

Both dev machines push and pull through GitHub. The Mac and Pixel only connect in; the Windows laptop is both a dev machine and a client of Mint.

**Machine roles**

| Machine | Role | Reached by |
| --- | --- | --- |
| Linux Mint server | Always-on dev machine: repos, Go and Node toolchain, Claude Code, tmux | SSH or mosh, RustDesk, Claude Remote Control |
| Windows laptop | Dev machine in WSL2 Ubuntu 24.04 (runs VistA); native Windows for release tests; travels with you | Used directly; when awake and online, RustDesk, SSH on 22 (Windows) and 2222 (WSL), Claude Remote Control |
| Mac M1 laptop | Remote access only | SSH or mosh and RustDesk to Mint and the Windows laptop |
| Pixel 8 | Remote access only | Termux SSH or mosh, RustDesk, Claude app |

**Key decisions**

| Decision | Choice | Why |
| --- | --- | --- |
| Source of truth | GitHub, for all code and master documents | Every machine has equal rights; any one can be lost or replaced |
| Dev machines | Mint and WSL on the Windows laptop, set up the same way | Same toolchain, Claude Code and conventions on both, so work moves freely |
| Tailscale | Native client on every device; on Windows, the host only, never inside WSL | Tailscale says running it on the host and inside WSL2 at once breaks traffic; mirrored networking puts WSL on the host's tailnet address |
| WSL2 distro | Ubuntu 24.04 | VistA needs Linux; same base as Mint and the toolkit's tested VM |
| Native Windows | Release tests only, in Windows Sandbox or a standard test account | Matches a real user; keeps test builds away from your dev account |
| RustDesk | Direct IP access over the tailnet, no relay server | Tailscale already handles reachability and encryption |
| Always on | Mint only | The Windows laptop travels, so it's reachable only while awake and online |

## Phase 1: Tailscale tailnet and access rules

Goal: every machine on one private network, with access limited to what each role needs.

1. Install Tailscale on Mint, the Windows laptop, the Mac and the Pixel, all signed in to one account.
2. Name the machines clearly (`minty`, `dell-win11`) and enable MagicDNS. Connect by the full MagicDNS name (`dell-win11.warg-torino.ts.net`): a bare name can resolve to a LAN address instead.
3. Tag both dev machines `tag:dev` and disable key expiry on them.
4. On the Windows laptop, turn on unattended mode so Tailscale runs before anyone signs in. Install it on the Windows host only, not inside WSL; WSL reaches the tailnet through mirrored networking (Phase 4).
5. On Mint, turn on Tailscale SSH.

**Access rules**

| From | To | Allowed |
| --- | --- | --- |
| Your devices (Mac, Pixel, either dev machine) | Mint | Tailscale SSH, UDP 60000–61000 (mosh), TCP 21118 (RustDesk) |
| Your devices (Mac, Pixel, Mint) | Windows laptop | TCP 22 (Windows OpenSSH), TCP 2222 (SSH into WSL), UDP 60000–61000 (mosh to WSL), TCP 21118 (RustDesk), TCP 3389 (RDP fallback) |
| Mint | Windows laptop | The VistA service ports you expose from WSL |
| Anyone | Mac, Pixel | Nothing; they only connect out |

Release builds under test run only in Windows Sandbox or the standard test account, which hold none of your SSH keys or GitHub credentials.

## Phase 2: Linux Mint server

Goal: Mint stays up, takes SSH and desktop sessions from anywhere on the tailnet, and keeps Claude sessions alive between devices.

**Always on**

1. Power Management: never suspend, screen blank only.
2. Enable automatic login to a Cinnamon session on X11 (Mint's default). RustDesk needs a running desktop session, and works best on X11.
3. Set unattended upgrades to security updates only, with no automatic reboot.

**SSH**

1. Tailscale SSH is the main way in (Phase 1).
2. Keep OpenSSH server as a fallback: keys only, no root login, password login off, allowed users limited to your account.
3. Install mosh for the phone and unreliable links.

**Claude Code and sessions**

1. Claude Code installed with the native Linux installer; repos stay in your existing workspace folder.
2. Each repo has a CLAUDE.md and a project permission allowlist for routine commands (build, test, lint, git status and diff). Push, release and delete stay on ask.
3. One tmux session per repo; SSH logins attach to it automatically. Large scrollback, mouse on, hostname in the status line.
4. Start Claude inside tmux with Remote Control enabled, so the same session also opens in the Claude Android app or at claude.ai/code. Remote Control needs a Pro, Max, Team or Enterprise plan.
5. Add an SSH config entry on Mint for the Windows laptop, native and WSL (Phase 4), so Claude can run test commands there by host name.

## Phase 3: RustDesk over Tailscale

Goal: full desktop access to Mint and Windows by tailnet address, with no RustDesk servers involved.

1. Install RustDesk on Mint, Windows, the laptop and the phone.
2. On Mint and Windows, open RustDesk settings, unlock Security, and turn on **Enable direct IP access** (it listens on TCP 21118, allowed in Phase 1).
3. Set a permanent password on Mint and Windows instead of the one-time password, so you can connect unattended.
4. On Windows, install RustDesk as a service so it works at the sign-in screen and after a reboot. On Mint, enable its service so it starts with the desktop session.
5. To connect, type the machine's 100.x tailnet address (or MagicDNS name) in the remote ID box and enter the password.
6. RustDesk will show the link as direct and unencrypted. That is expected: the tailnet already encrypts it.
7. As built on the laptop (2026-12-13, decision 0010): RustDesk's **IP whitelist** holds only Tailscale's ranges (`100.64.0.0/10, fd7a:115c:a1e0::/48`), so connections through RustDesk's public relay are refused; clients connect by the 100.x address, not the RustDesk ID. Steps: `docs/runbooks/remote-access.md`.

Use RustDesk for GUI checks (VS Code extensions, installer prompts, Windows dialogs) and SSH for everything scriptable.

## Phase 4: Windows laptop (WSL dev side and native test side)

Goal: WSL2 Ubuntu 24.04 is a full dev machine matching Mint and runs VistA; native Windows stays clean for release tests; and the laptop works as a client of Mint when you travel.

**Accounts**

1. Use your own admin account for setup and for WSL. WSL distros belong to one Windows user, so VistA and WSL development live under this account.
2. Create a standard (non-admin) account named for testing. The toolkit installs per user and needs no admin rights, so testing as a standard user matches what real users do.

**Host settings**

1. Power when plugged in: closing the lid does nothing and the laptop never sleeps, so it stays reachable when docked. On battery: normal sleep; it's offline while asleep.
2. Windows Update: active hours 07:00 to 01:00; restart notifications on (`docs/runbooks/updates.md`).
3. Windows 11 Pro: turn on the Windows Sandbox optional feature for clean-install tests.
4. Defender and SmartScreen at their defaults, except: attack surface reduction rules block (the ransomware rule audits first) and potentially unwanted apps are blocked (`docs/runbooks/hardening.md`). The toolkit's programs are unsigned, so any warning they raise is a real user's experience worth recording.
5. As a client of Mint: Windows Terminal with profiles for Mint (SSH) and the local WSL distro, the built-in OpenSSH client, RustDesk, and VS Code with the WSL and Remote - SSH extensions.

**Software (installed with winget)**

| Package | Why |
| --- | --- |
| PowerShell 7 | Test both it and the built-in Windows PowerShell 5.1 |
| Git and GitHub CLI | Clone repos and download release assets for native builds |
| Go and Node LTS | Build tools natively on Windows when you need to |
| VS Code | Check the toolkit's .vsix extensions (M Language Tools, VistA Compass, VistA Atlas) |
| RustDesk, Tailscale | Remote access (Phases 1 and 3) |

**OpenSSH server (as built 2026-12-13, rebuild step Ssh)**

| Part | As built | Why |
| --- | --- | --- |
| Windows sshd | Port 22; keys only; `AllowUsers rafael`; keys in `C:\ProgramData\ssh\administrators_authorized_keys`, writable by Administrators and SYSTEM only | `rafael` is an administrator, and Windows sshd reads administrators' keys from there, ignoring the file if anyone else can change it. The test account doesn't exist yet, so keys go to `rafael` |
| SSH shell | PowerShell 7, `C:\Program Files\PowerShell\7\pwsh.exe` (the `.msi`, pinned in winget) | The Store (MSIX) package failed over SSH three times (`ssh.md`, Lessons 2026-12-15 and 2026-12-20; decision 0019). Without the `.msi`, step Ssh falls back to Windows PowerShell 5.1. The profile skips the Oh My Posh prompt over SSH |
| Ubuntu sshd | Port 2222; keys only, no root, `AllowUsers rafael`; `ssh.service` rather than `ssh.socket` | Mirrored networking shares the laptop's ports with Ubuntu, and Windows sshd has 22. Installing `openssh-server` starts sshd on 22 by itself and fails, so port 2222 is written first and the package's own start is held back |
| Firewalls | Windows rule `OpenSSH-Server-In-TCP` (22) and WSL's Hyper-V rule `WSL-SSH-2222` (2222), both from 100.64.0.0/10 and fd7a:115c:a1e0::/48 only | Tailscale's IPv4 and IPv6 ranges; a Tailscale name can resolve to either. WSL's Hyper-V firewall blocks all inbound by default. The address limit is in the firewall only: Windows sshd refused `AllowUsers rafael@100.64.0.0/10` from a Tailscale address |
| Keys allowed | `config/ssh/authorized_keys`, one line per machine (minty now) | One list for Windows and Ubuntu |
| Keep-alive | Task `Start Ubuntu` at sign-in, not at boot (rebuild step Wsl; decision 0010) | Ubuntu, and so port 2222, runs only while a `wsl.exe` process is open |
| Client side | On minty, `~/.ssh/config` maps `dell-win11` to `dell-win11.warg-torino.ts.net` | The bare name resolved on minty to the laptop's home Wi-Fi address, which the firewall drops, so ssh hung |

**WSL2: VistA and secondary development**

WSL2 Ubuntu 24.04 is a full dev machine, set up to match Mint, and runs VistA (which needs Linux). It can grow into your main dev machine without any change here.

*Sizing.* The toolkit's notes put a full VistA setup at 16 GB of memory and about 30 GB free on drive C. Check the PC meets that before giving memory to WSL.

*Global settings: `.wslconfig` in your Windows user profile, `[wsl2]` section*

| Setting | Value | Purpose |
| --- | --- | --- |
| networkingMode | mirrored | WSL shares the host's interfaces, so the host's tailnet address reaches sshd and VistA |
| memory | enough for VistA, leaving Windows at least 4 GB | Stops VistA and builds starving the release tests |
| processors | total cores minus 2 | Keeps Windows responsive |
| vmIdleTimeout | -1 | Never shut the VM down when idle |
| firewall | true | Only ports you open are reachable |

*Per-distro settings: `/etc/wsl.conf`*: systemd on; Windows PATH appended, WSL's default (decision 0032); default user set to your Linux user.

Steps:

1. Install WSL2 and Ubuntu 24.04 under your own account. Restart WSL fully after writing the settings files.
2. Add a Task Scheduler job that starts the distro with a long-running process, so VistA and sshd stay up. As built: the task `Start Ubuntu` runs at your sign-in, not at boot, which is enough while you sign in after every restart (after a Windows Update restart Windows signs in again by itself and locks, so the task runs: `docs/runbooks/updates.md`). A boot task was looked at and left out (decision 0010): it would store the Windows password or use a logon type in which WSL is unreliable.
3. Hyper-V firewall rules for the WSL VM: TCP 2222 (SSH), UDP 60000–61000 (mosh), and the VistA service ports you use.
4. OpenSSH server inside WSL on port 2222: keys only, no root, password login off, your user only (see "OpenSSH server (as built)" above).
5. Run VistA as a systemd service so it starts whenever WSL does.
6. Dev setup, matching Mint: repos in the Linux home folder (never under `/mnt/c`), Go and Node through mise, gh, tmux, Claude Code with the native installer, the same CLAUDE.md per repo. Sync with Mint through GitHub only.
7. For clean tests of the toolkit's WSL route, import a second, empty Ubuntu distro so test installs never touch the VistA distro.

## Phase 5: Release test workflow for vista-forge toolkit

Goal: every Windows release from [vista-forge/toolkit-releases](https://github.com/vista-forge/toolkit-releases) is installed and checked the way a user would, before it's announced.

What a release ships for Windows: one `windows_amd64` zip plus a SHA256SUMS file. The install script verifies the checksum, unpacks to the user's local app data folder, adds it to the user Path, and installs the VS Code extensions if VS Code is present.

**Test matrix per release**

| Case | Environment | Shell | Who runs it |
| --- | --- | --- | --- |
| Fresh install, one-line script | Windows Sandbox | Windows PowerShell 5.1 | You, in RustDesk |
| Fresh install, manual zip steps | Windows Sandbox | Windows PowerShell 5.1 | You, in RustDesk |
| Upgrade over previous version | Test account | PowerShell 7 | Claude over SSH |
| Script options (pinned version, no Path change, no VS Code, install from a local folder) | Test account | PowerShell 7 | Claude over SSH |
| VS Code extensions load and work | Test account | n/a | You, in RustDesk |
| CLI against your IRIS VistA web address | Test account | PowerShell 7 | Claude over SSH |
| WSL route | WSL2 Ubuntu 24.04 | bash | Claude over SSH |

**Steps for each release**

1. Note the version and read its release notes.
2. Run the fresh-install cases in a new Windows Sandbox (it starts clean every time).
3. Confirm the checksum check passes, then open a new PowerShell window and check `m --version` matches the release.
4. Run the upgrade and option cases on the test account. Claude on Mint can do these over SSH and report output.
5. Open VS Code in RustDesk and check each extension activates.
6. Run a short CLI session against your VistA (connect, list instances, one read-only command).
7. Record results in one place per release (a release-test issue or a results file): version, cases passed, failures, SmartScreen or Defender prompts.
8. Reset the test account: remove the install folder, its Path entry and the saved instances folder, so the next upgrade test starts from a known state.

## Phase 6: Remote-access clients and working pattern

**Mac M1 laptop (remote access only)**

1. Install Tailscale, a terminal with mosh, and RustDesk.
2. Add SSH config entries: `minty` (Tailscale SSH), `dell-win11` (port 22) and the same host on port 2222 for WSL, each with the full MagicDNS name as HostName. Use one key per device, and add its public key to the laptop's `config/ssh/authorized_keys`.
3. Attach to the tmux session on whichever dev machine you're working on; use RustDesk for either desktop.

**Pixel 8 (remote access only)**

| Tool | Use |
| --- | --- |
| Tailscale app, set to always-on VPN | Network |
| Termux with mosh and openssh | Shell on Mint or WSL; attach tmux |
| Claude app | Remote Control: follow Claude on either dev machine and approve steps |
| RustDesk | Quick look at either desktop |

**Windows laptop as a client of Mint**

1. Windows Terminal profile that opens SSH to Mint, landing in tmux.
2. VS Code Remote - SSH to Mint for work that lives there; the WSL extension for local work.
3. RustDesk to Mint's desktop when you need a GUI.
4. Settings Sync on in VS Code, so editor settings match on every machine.

**Working pattern**

- Commit and push before you switch machines; pull when you arrive. GitHub is the only sync path, for code and master documents alike.
- Each dev machine runs its own tmux and Claude sessions with Remote Control, so the Pixel can follow either.
- Release checks: Claude on either dev machine runs the scripted native Windows tests over SSH; GUI checks happen at the laptop or in RustDesk.
- When the laptop is asleep or offline, Mint is the always-on machine to fall back to.

## Phase 7: Verification and failure recovery

**Acceptance checks**

- [ ] Reboot Mint unattended: it comes back online in Tailscale and RustDesk shows the desktop.
- [ ] Windows laptop plugged in with the lid closed: stays online; RustDesk reaches the sign-in screen; SSH on 22 and 2222 answers.
- [ ] After a Windows reboot: WSL starts and the VistA service is running within 2 minutes.
- [ ] Mac: SSH to Mint and to WSL lands in tmux; RustDesk reaches both desktops.
- [ ] Pixel: mosh to Mint survives switching Wi-Fi to mobile data; Remote Control sessions from both dev machines appear in the Claude app.
- [ ] Windows laptop away from home: SSH and VS Code Remote-SSH to Mint work.
- [ ] Mint: reaches the VistA ports on the Windows laptop; Claude runs a PowerShell command on Windows over SSH.
- [ ] Password login refused on Mint, Windows OpenSSH and WSL sshd.
- [ ] Neither dev machine is reachable from outside the tailnet.
- [ ] A branch pushed from WSL pulls cleanly on Mint, and the reverse.
- [ ] One full release test (Phase 5) completed and recorded.

**When something breaks**

| Symptom | Likely cause | Recovery |
| --- | --- | --- |
| RustDesk to Mint shows a black screen | No desktop session, or a Wayland session | Confirm auto-login to Cinnamon on X11 |
| RustDesk to Windows fails after reboot | RustDesk not running as a service | Install the service from RustDesk settings |
| Machine offline in Tailscale | Asleep, or Windows not in unattended mode | Check power settings; turn on unattended mode |
| SSH from Mint to the laptop hangs | The name resolved to a LAN address, which the firewall drops | Use the full MagicDNS name; `getent hosts dell-win11` shows where the name goes |
| SSH from Mint to Windows refused | Key not listed, or the sshd config changed | The laptop's `OpenSSH/Operational` event log says why; rerun step Ssh |
| Commands from Mint run in the wrong shell | Default SSH shell not set | Rerun step Ssh (it sets PowerShell 7, or 5.1 if the `.msi` isn't installed) |
| `m` not found after install | Old PowerShell window | Open a new window; the Path change applies to new sessions |
| Remote Control session missing | Not started with Remote Control, or plan setting | Restart Claude in tmux with Remote Control on |
| SSH to WSL on 2222 times out | Hyper-V firewall rule missing, mirrored mode off, or WSL stopped | SSH to Windows on 22, restart WSL, recheck the firewall rule and .wslconfig |
| WSL and VistA stop when idle | Nothing keeps a `wsl.exe` open | Check the `Start Ubuntu` task ran at sign-in (`Start-ScheduledTask 'Start Ubuntu'`) |
| Windows and WSL traffic broken over Tailscale | Tailscale installed inside WSL as well as on the host | Remove Tailscale from WSL; keep it on the host only |

**Sources:** [vista-forge toolkit-releases](https://github.com/vista-forge/toolkit-releases) · [Tailscale: RustDesk over a tailnet](https://tailscale.com/docs/solutions/access-remote-desktops-with-rustdesk) · [Tailscale: WSL 2 considerations](https://tailscale.com/docs/install/windows/wsl2) · [Microsoft: WSL networking](https://learn.microsoft.com/windows/wsl/networking) · [Claude Code: Remote Control](https://code.claude.com/docs/en/remote-control)
