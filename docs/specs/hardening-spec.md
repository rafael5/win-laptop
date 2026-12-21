# Windows laptop hardening spec

Dec 12, 2026 · @rafael richards

## Summary

Lock the laptop down in layers with one PowerShell script, kept in git, that can check, apply and report every setting. The core of it: deny all outbound traffic by default and allow only listed programs, allow only approved programs to run, keep daily work in a standard account, and turn off every Microsoft data flow that Windows lets you turn off.

**Scope (decision 0010).** This laptop stays on at home and is used remotely; theft is not a concern. Only the practical part of this spec is carried out: week 1 of step Harden plus the short list in "Still to do" below. The rest of the spec stays as the reference design if that changes.

**Threat model**

| Threat | Main control |
| --- | --- |
| Malware or a malicious package (npm, pip, VS Code extension) | App allow-listing, standard account, Defender with attack surface reduction rules |
| Apps and Windows phoning home | Outbound firewall allow-list, telemetry and AI policies |
| Microsoft data collection | Lowest diagnostic level your edition allows, Recall and Copilot removed, Microsoft account not used |
| Lost or stolen laptop | BitLocker with a startup PIN, Secure Boot |
| Network attacks on public Wi-Fi | Inbound firewall closed except Tailscale, legacy protocols off |
| Silent drift after updates | Scheduled audit run that reports any setting that changed |

**What hardening can't do.** Windows is Microsoft's operating system, so you can't fully remove Microsoft from it and stay secure. Security updates and Defender signatures come from Microsoft and must be allowed. On Home and Pro, some diagnostic data still goes to Microsoft; only Enterprise and Education can turn it fully off. The goal is that every remaining connection is known, listed and allowed on purpose.

**First decision: edition.** Check Settings > System > About. Pro is the minimum for this spec (local Group Policy, BitLocker). Enterprise or Education is better: it is the only way to set diagnostic data to off.

## Layers of control

```mermaid
flowchart TB
  S["Hardening script and settings file in git<br/>audit, apply, report, rollback"]
  subgraph L[Layers of control]
    N["1. Network<br/>outbound allow-list, inbound only over Tailscale, encrypted DNS"]
    E["2. What may run<br/>app allow-list, ASR rules, standard daily account"]
    P["3. Microsoft data flows<br/>lowest diagnostic level, Recall and Copilot removed, ads and sync off"]
    F["4. Platform<br/>BitLocker with PIN, Secure Boot, memory integrity, Defender"]
  end
  A["Audit and drift<br/>Sysmon, PowerShell logs, firewall drops,<br/>app control blocks, weekly drift report"]
  S --> L
  S --> A
  N --> A
  E --> A
  P --> A
  F --> A
```

An attack or a data leak has to get past every layer. The audit trail watches all four and reports any drift back into the repo.

## Script design

Decision 0007. Hardening is one more step of the rebuild script, not a separate tool: `scripts/Invoke-Rebuild.ps1 -Step Harden` reads `config/hardening/settings.json` and works like the Desktop step (rebuild module spec). Without `-Apply` it lists every setting as `[ok]` or `[change]`, with the current value next to each change; with `-Apply` (administrator) it sets the ones that differ. A write Windows refuses is reported as `[failed]`, the rest still run, and the step then fails naming what was not set. Restart afterwards.

Each entry in the settings file has an ID (`HRD-P` platform, `HRD-T` telemetry and AI, `HRD-N` network, `HRD-A` attack surface reduction, `HRD-L` logging, `HRD-S` services), a plain-language description, a registry path, value name, type and value. All settings are registry values, most of them Group Policy keys under `HKLM\SOFTWARE\Policies`, so no LGPO tool is needed and Windows Update can't quietly undo them.

**Rollback.** The `[change]` lines of the run before `-Apply` show each old value (or "not set"). To undo one setting, take it out of the settings file and set the old value back by hand (or delete a value that was not set before), then record it in the runbook.

**Not built, on purpose (keep it simple):** separate Report and Rollback modes, restore points, code signing, event-log logging of runs. Git history and the step's own output cover them; revisit if app control is enforced (it would need the script signed).

### What `-Step Harden` sets now (week 1 of the rollout)

| Module | Settings |
| --- | --- |
| 1 Platform | UAC asks for a password on the secure desktop; no Microsoft account sign-in; lock after 5 minutes; Remote Desktop and Remote Assistance off; memory integrity and LSA protection checked (already on); feature updates deferred 60 days; lid close on battery hibernates; on AC power, lid close does nothing and the laptop never sleeps (decision 0010: stays reachable); Defender blocks potentially unwanted apps; `sudo` on, inline (HRD-P15, decision 0016) |
| 2 Telemetry and AI | Diagnostic data Required; DiagTrack and dmwappushservice disabled; no feedback prompts, tailored experiences, advertising ID, activity history, clipboard sync, inking and typing data, app launch tracking; Recall, Click to Do and Copilot off; no web or Bing results in search, no search highlights; location off; settings sync off; OneDrive can't sync; Edge: no background mode, startup boost, diagnostic data, ad personalization or sidebar; Error Reporting off; Defender never sends samples; MRT doesn't report; Delivery Optimization from Microsoft only; Citrix Workspace: no CEIP, heartbeat or public IP address to Citrix Analytics (decision 0024) |
| 3 Network (learning phase) | LLMNR off; file sharing server and Remote Registry disabled; firewall logs dropped and allowed connections on private and public networks; RustDesk's inbound firewall rules allow only Tailscale addresses (decision 0010; its installer opens them to every address, and an update may again) |
| 4 App control | The attack surface reduction rules below: the ransomware rule (HRD-A10) in audit mode (it flags the toolkit), the rest blocking (decision 0010); Defender blocks potentially unwanted apps (HRD-P14) |
| 5 Logging | PowerShell 5.1 and 7 script block logging; PowerShell log 256 MB, Security 256 MB, System and Application 64 MB |
| 6 Services (decision 0009) | Disabled: network discovery (SSDP, UPnP, Function Discovery, Network Connected Devices Auto-Setup, Windows Connect Now); NetBIOS helper; WinRM, WebDAV client, Remote Desktop Services; compatibility inventory, compatibility assistant, Error Reporting, Windows AI host; Print Spooler and printer notifications; geolocation and maps; Xbox; phone, telephony, SMS, mobile hotspot, payments and wallet; media sharing, retail demo, parental controls, SNMP trap, iSCSI; Citrix Workspace's updater (winget updates it) and App Protection service and drivers (decision 0024) |

**Services that are never disabled.** SSH, Tailscale, WSL and RustDesk depend on these, so no hardening entry may disable them; a test in `tests/` enforces the list: sshd, Tailscale, RustDesk, WSLService, vmcompute, hns, HvHost, nvagent, SharedAccess (WSL networking), iphlpsvc, BFE and mpssvc (firewall), Dnscache (MagicDNS), Dhcp, nsi, netprofm, NlaSvc, Wcmsvc, WlanSvc, LanmanWorkstation, RpcSs, RpcEptMapper, DcomLaunch, Schedule (it runs the `Start Ubuntu` task), WinHttpAutoProxySvc, CryptSvc, EventLog, WinDefend, wuauserv, UsoSvc, DoSvc, DellClientManagementService (Dell Command Update).

Widgets are off through `gpedit.msc` (desktop module spec): Windows refuses that policy from a script. Built-in Administrator and Guest are disabled by Windows already.

### Still to do (decision 0010)

Each one a small change, approved on its own.

| Item | How |
| --- | --- |
| RustDesk: direct IP access, IP whitelist of the Tailscale ranges, strong permanent password | Done 2026-12-13: by hand in RustDesk (`remote-access.md`); its firewall rules are narrowed to the tailnet by step Harden |
| Tailscale ACL: only Rafael's devices reach `dell-win11` | Done 2026-12-13, checked in the admin console: grant `autogroup:member` to `*` (all ports); `autogroup:shared` gets only `tcp:8444`, and only minty is shared |
| Ransomware ASR rule (HRD-A10) from audit to block | Open. Reviewed 2026-12-21: 17 audit events in 7 days named the rule on the toolkit (`m.exe`, `m-iris.exe`, `m-ydb.exe`, `v.exe` starting `cmd.exe` and `powershell.exe`), so blocking would break the toolkit. HRD-A10 stays in audit until a choice is made between keeping it there and blocking with the toolkit folders excluded from this rule (`hardening.md`). The other ASR rules block since 2026-12-13 |
| Never sleep on AC power, lid close does nothing | HRD-P12, HRD-P13 in step Harden. BIOS power-on after a power cut left out: the battery covers a power cut |
| Windows Update and Defender automatic, active hours set | Windows default; active hours 07:00 to 01:00 set by hand 2026-12-13 (`updates.md`) |

### Not doing (decision 0010)

| Item | Why not |
| --- | --- |
| BitLocker with a startup PIN | Theft protection only; the PIN would leave the laptop unreachable after a restart |
| Firmware password, USB boot off | Theft protection only |
| App Control for Business | Heavy upkeep, needs signed scripts, blocks the unsigned toolkit |
| Outbound firewall allow-list and block, Sysmon | Upkeep with every new tool; inbound firewall and Tailscale cover the remote risk |
| Weekly scheduled audit | Run step Harden by hand now and then |
| Standard daily account | Claude Code, VS Code and WSL are per user; moving them costs more than it gains |
| Encrypted DNS, OneDrive uninstall | Little gain; OneDrive sync is already blocked by policy |
| Defender network protection | Can get in the way of WSL and development traffic; SmartScreen already checks downloads and sites |
| Ubuntu starts at boot, not at sign-in | The task would have to store the Windows password or use an S4U logon, in which WSL is unreliable. After an unattended restart, RustDesk (a service) and sshd on port 22 still answer; signing in once through RustDesk starts Ubuntu and port 2222. After a Windows Update restart Windows signs in again by itself and locks, so Ubuntu starts without that (`updates.md`) |
| Telemetry scheduled tasks, NetBIOS, WPAD, per-app privacy permissions, PowerShell transcription | Little gain over what is set (DiagTrack is off); transcripts would also record secrets typed at the prompt |
| IPsec and VPN services, Bluetooth, fingerprint reader, Connected Devices, whesvc | Kept by choice (decision 0009) |
| Firefox policy file | Firefox is installed (winget, decision 0020) and is the default browser, but runs with its own defaults; the policy file is not written yet |

**Starting point.** Microsoft's Windows 11 security baseline (Security Compliance Toolkit) remains the reference to compare against quarterly.

## Source control: one repo is the source of truth

Everything that defines or manages the laptop lives in one private GitHub repo, `rafael5/win-laptop`, from day one: specs, decisions, scripts, settings, policies, and the reports of each run. The laptop is never changed by hand; every change is a commit, then an Apply run.

**Repo layout**

| Folder | Holds |
| --- | --- |
| `docs/specs/` | This hardening spec and the laptop's part of the dev environment spec, as Markdown (the master copies) |
| `docs/decisions/` | One short record per decision: what was chosen, why, date |
| `docs/runbooks/` | Rebuild from a clean install, recovery, adding new software, release testing |
| `config/` | The settings file and every policy it points to: firewall allow-list, app control policy, ASR rules, apps to install and remove, Firefox policy file, WSL settings, SSH server settings, Sysmon config |
| `scripts/` | The entry script and one module per hardening module |
| `tests/` | Automated checks for the scripts |
| `reports/` | Dated Audit and Apply reports, each naming the commit that was applied |

**Rules**

- No secrets in the repo: BitLocker recovery keys, SSH private keys, Tailscale auth keys and passwords stay in your password manager. Secret scanning and push protection on in GitHub.
- Branch protection on `main`; signed commits.
- Every Apply run records the commit hash it applied, so the laptop's state always traces to a commit.
- Config releases are tagged (for example `2026.12.1`), so you can roll back to a known state.
- The lint and tests are run by hand when wanted; there is no CI (decision 0014).
- Tailscale access rules and RustDesk settings live outside the laptop, but a copy of each is kept here so the repo describes the whole setup.

**Bootstrap on a clean install:** install Git with winget, clone the repo, run Audit, then Apply. App control and firewall rules for Git and GitHub are part of the first Apply, so the laptop can always pull its own config.

## Module 1: Platform security

Goal: the hardware and core OS protections are on before anything else.

| Area | Setting |
| --- | --- |
| Accounts | Local accounts only, no Microsoft account sign-in. Daily work in a standard account; a separate admin account used only to install or change things. Built-in Administrator and Guest disabled. |
| UAC | Always prompt for credentials (not just a yes/no click), including on the secure desktop |
| sudo | Windows `sudo` on, inline mode: `sudo <command>` runs one command as administrator in the same window, after the UAC password prompt (decision 0016) |
| Disk | BitLocker on the system drive with TPM plus a startup PIN; recovery key stored offline, not in a Microsoft account |
| Boot | Secure Boot on; firmware (BIOS/UEFI) password set; boot from USB disabled in firmware |
| Virtualization-based security | Memory integrity (HVCI) and LSA protection on. Credential Guard needs Enterprise or Education, so it is not available on Pro. Check WSL2 and VS Code still work after enabling. |
| Defender | Real-time and tamper protection on; cloud-delivered protection on (it sends details of suspicious files to Microsoft); automatic sample submission set to "never send" if you prefer |
| Updates | Windows Update on, security updates installed promptly; feature updates deferred 60 days so the script can be checked against them first |
| Remote access | Remote Desktop off except as a deliberate fallback; Remote Assistance off |
| Sleep and lock | Screen locks after 5 minutes; hibernate instead of sleep when the lid closes on battery, so BitLocker protects the disk |

## Module 2: Microsoft telemetry, ads and AI features

Goal: every Microsoft data flow that has an off switch is off, enforced by policy so Windows Update can't quietly turn it back on.

| Area | Setting | Note |
| --- | --- | --- |
| Diagnostic data | Lowest level the edition allows: off on Enterprise and Education, Required on Pro | Pro can't go to off |
| Optional data flows | Tailored experiences, inking and typing data, feedback prompts, advertising ID, activity history, app launch tracking all off |  |
| Recall | "Allow Recall to be enabled" disabled, snapshots off, Recall component removed | Only present on Copilot+ PCs |
| Copilot | Copilot app removed by policy; Copilot in Edge off | Removal policy only works if Copilot hasn't been used in the last 28 days |
| Search | Web results and Bing in Start search off; search highlights off |  |
| Widgets, news, ads | Widgets off; suggested apps, tips, lock-screen ads and Start recommendations off |  |
| Location and sensors | Location service off by default; per-app permissions for camera, microphone, contacts, etc. all off except named apps |  |
| Cloud sync | OneDrive removed; settings sync off; clipboard history sync off | Your files sync through GitHub instead |
| Edge | Kept (Windows needs it) but blocked from running in the background, its telemetry off, never the default browser |  |
| Error reporting | Windows Error Reporting off | Trade-off: crash fixes may arrive more slowly |
| Defender reporting | Sample submission off; Microsoft's Malicious Software Removal Tool reporting off |  |
| Scheduled tasks and services | Telemetry tasks (Customer Experience Improvement Program, compatibility appraiser) and the Connected User Experiences service disabled | Re-checked after every feature update |

Anything Windows still sends after this is caught by the outbound firewall in Module 3.

## Module 3: Network control

Goal: nothing reaches the internet unless it's on a list you wrote, and nothing reaches the laptop except over Tailscale.

**Recommendation: built-in Windows Firewall, outbound deny by default, scripted allow-list.** It fits a script-and-audit approach: every rule lives in the settings file in git, and the script can prove the live rules match. A third-party firewall such as Portmaster gives friendlier per-app prompts and domain filtering, but adds another kernel-level driver and keeps its rules outside your repo. Use it, if at all, only as a viewer during the learning phase, then remove it.

**Rollout in two steps**

1. Learning phase (1–2 weeks): outbound still allowed, but firewall logging and Sysmon network events record which program connects where. The script turns the logs into a draft allow-list.
2. Enforcement: review the draft, keep only what you recognize, then switch the outbound default to block.

**Starting allow-list (outbound)**

| Program or service | Why |
| --- | --- |
| Windows Update, Defender updates, Windows time, DNS client | Security updates and basic networking |
| Tailscale | Remote access and the tailnet |
| Your browser | Web |
| Git, OpenSSH client, GitHub CLI, winget | Code and package installs |
| VS Code | Editor, extensions, Remote-SSH |
| RustDesk | Remote desktop over the tailnet |

Everything else is blocked and logged. Delivery Optimization (peer-to-peer update sharing) is set to download from Microsoft only.

**WSL2 traffic** passes through the separate Hyper-V firewall, not the Windows Firewall rules above. Limit the WSL VM's outbound traffic to ports 22, 53, 80 and 443 plus the tailnet, and allow inbound only on the ports from the main spec (2222, mosh, VistA).

**Inbound and local network**

- Every Wi-Fi network treated as Public; inbound blocked except the Tailscale interface for SSH, RustDesk and mosh.
- LLMNR, NetBIOS over TCP/IP, WPAD proxy discovery and SMBv1 off; file sharing server off.
- Remote Registry and other remote management services disabled.

**DNS:** encrypted DNS (DNS over HTTPS) to a filtering resolver such as Quad9 or NextDNS, which also blocks known malware and tracker domains.

## Module 4: Application control

Goal: only software you approved can run, and the built-in apps you don't use are gone.

**App allow-listing with App Control for Business** (formerly WDAC; policies take effect on all Windows 11 editions)

1. Start from Microsoft's template that allows Windows and Microsoft-signed components.
2. Add publisher rules for each app you approve (for example Mozilla, Git, GitHub, Tailscale, the VS Code publisher, RustDesk) and a rule for your own signed hardening script.
3. Run in audit mode for 2 weeks; the script collects every "would have blocked" event and proposes rules.
4. Switch to enforced mode. Unsigned scripts then run in PowerShell's restricted Constrained Language mode.
5. New software means a rule change in git and a re-run of Apply, so every addition is recorded.

Linux programs inside WSL are not covered by this policy; WSL needs its own hygiene (Module 5 and the main spec).

**Install sources:** winget from a pinned list of package IDs. Microsoft Store blocked from installing apps but left in place for system updates.

**Remove built-in apps you don't use:** Xbox apps, consumer Teams, Clipchamp, News, Weather, Solitaire, Phone Link, Get Help, Feedback Hub, Bing apps and similar. The list lives in the settings file, so each removal is deliberate.

**Defender attack surface reduction rules, in block mode**

| Rule | Stops |
| --- | --- |
| Block credential stealing from LSASS | Password dumping |
| Block abuse of exploited vulnerable signed drivers | Kernel-level attacks through old drivers |
| Block executable content from email and webmail | Malicious attachments |
| Block untrusted and unsigned processes from USB | USB-borne malware |
| Block persistence through WMI event subscription | Hidden auto-start malware |
| Block Office and Adobe Reader from creating child processes | Document-based attacks |
| Block JavaScript or VBScript from launching downloaded executables | Script droppers |
| Use advanced protection against ransomware | Ransomware |

Each rule starts in audit mode so you can see what it would block, then moves to block. On this laptop all but the ransomware rule moved to block on 2026-12-13, after one harmless event (svchost reading LSASS at boot); the ransomware rule waits a week, because it can block new unsigned programs such as the toolkit.

## Module 5: Auditing and monitoring

Goal: you can see what ran, what connected where, and whether any setting drifted.

| What | How | Answers |
| --- | --- | --- |
| Process and network activity | Sysmon (Microsoft Sysinternals) with a published community config, kept in the repo | Which program started, what launched it, where it connected |
| PowerShell | Script block logging and module logging on; transcription to a local folder | Exactly what any script ran |
| Logons and privilege use | Advanced audit policy from the Microsoft baseline | Who signed in, when admin rights were used |
| Firewall | Dropped and allowed connection logging | What tried to get out and was stopped |
| App control and ASR | Their own event logs | What was blocked or would have been |
| Drift | Audit mode scheduled weekly and after every Windows update; report committed to the repo | Which setting changed and when |
| WSL | unattended-upgrades on, sshd keys only, and a periodic package audit inside Ubuntu | The Linux side's own patch state |

Keep event logs large enough to hold at least 30 days. A short weekly review: the drift report, new firewall blocks, new app control blocks.

## Browsers and day-to-day apps

Use Firefox as the main browser, configured by the script through Firefox's enterprise policy file so its settings are in git and audited like everything else. Keep a second, stricter browser for general browsing.

**Browsers**

| Browser | Use it for | Why | Trade-off |
| --- | --- | --- | --- |
| Firefox, locked by policy file | Daily work: GitHub, docs, sites you sign in to | Independent engine; every setting scriptable (telemetry off, strict tracking protection, HTTPS-only, no sponsored content) | Needs the policy file to reach its best settings |
| Mullvad Browser | General browsing, research, untrusted links | Strong anti-fingerprinting out of the box; forgets everything on close | Many sites behave as if you're new each time |
| Brave | Only sites that need Chromium | Built-in tracker blocking | Chromium-based; crypto and AI extras to turn off |
| Edge | Nothing | Kept only because Windows depends on it | Blocked from running in the background |

**Browser extensions:** as few as possible, since each one can read your pages. uBlock Origin, plus your password manager's extension. Nothing else unless it earns its place.

**Desktop apps**

| Need | Choice | Instead of |
| --- | --- | --- |
| Password manager | KeePassXC (local file) or Bitwarden | Browser-stored passwords |
| Editor | VS Code with telemetry off, or VSCodium (no Microsoft telemetry; uses the Open VSX extension store, and your .vsix files install directly) | Default VS Code settings |
| PDF | SumatraPDF | Adobe Reader, Edge as PDF viewer |
| Documents | LibreOffice | Microsoft 365 desktop apps |
| Archives | 7-Zip | Third-party bundled archivers |
| Email | Thunderbird | Mail and Outlook apps |
| Messaging | Signal | Consumer Teams, Skype |

Every app on this list needs an allow-list entry in both app control (Module 4) and the outbound firewall (Module 3); that friction is deliberate.

## Rollout, maintenance and testing

**Rollout order**

1. Best start: a clean Windows install, set up offline with a local account, so no Microsoft account or preinstalled extras ever touch it.
2. Week 1: Modules 1, 2 and 5 applied; Module 3 (firewall) and Module 4 (app control, ASR) in learning or audit mode.
3. Weeks 2–3: review the logs, build the firewall and app allow-lists, commit them.
4. Week 3: switch firewall and app control to enforce, one at a time, a few days apart.

**Watch out: the toolkit under test is unsigned.** Enforced app control on the laptop will block the vista-forge toolkit's programs. Either run release tests only in Windows Sandbox, or add a per-release hash rule for the test account before each test.

**After every apply, check these still work**

- [ ] WSL2 starts, VistA runs, SSH on 2222 answers
- [ ] Tailscale connects; RustDesk and SSH reach Mint and the laptop
- [ ] VS Code with WSL and Remote-SSH; Claude Code inside WSL
- [ ] Git push and pull to GitHub from WSL and Windows
- [ ] Windows Update and Defender signature updates succeed
- [ ] Windows Sandbox opens and a release test runs
- [ ] Firefox, Mullvad Browser and your password manager work
- [ ] Audit mode reports zero unexpected differences

**Maintenance**

- Weekly: read the drift report and new block events (about 10 minutes).
- After each Windows feature update: run Audit; expect Microsoft to re-enable some features; re-apply and commit the report.
- When adding software: add the app control rule and firewall rule in git, then run Apply.
- Quarterly: compare your settings file against the latest Microsoft security baseline.

**Sources:** [Microsoft: Windows diagnostic data changes](https://learn.microsoft.com/windows/privacy/changes-to-windows-diagnostic-data-collection) · [Microsoft: App Control and AppLocker feature availability](https://learn.microsoft.com/en-us/windows/security/application-security/application-control/app-control-for-business/feature-availability) · [Microsoft: Windows AI policies (Recall, Copilot)](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-windowsai) · [Microsoft: Security Compliance Toolkit](https://learn.microsoft.com/en-us/windows/security/operating-system-security/device-management/windows-security-configuration-framework/security-compliance-toolkit-10) · [Microsoft: manage connections to Microsoft services](https://learn.microsoft.com/en-us/windows/privacy/manage-connections-from-windows-operating-system-components-to-microsoft-services) · [Privacy Guides: desktop browsers](https://www.privacyguides.org/en/desktop-browsers/) · [Safing: Portmaster vs simplewall](https://safing.io/blog/2022/04/11/portmaster-vs-simplewall/)
