# Windows laptop hardening spec

Dec 12, 2026 · @rafael richards

## Summary

Lock the laptop down in layers with one PowerShell script, kept in git, that can check, apply and report every setting. The core of it: deny all outbound traffic by default and allow only listed programs, allow only approved programs to run, keep daily work in a standard account, and turn off every Microsoft data flow that Windows lets you turn off.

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

One PowerShell entry script, a set of modules, and a settings file that is the single statement of how the laptop should be. All of it lives in the private GitHub repo described in the next section, so every change is reviewed and dated.

**Modes**

| Mode | What it does | Changes the system |
| --- | --- | --- |
| Audit | Compares every setting to the settings file and lists matches and differences | No |
| Apply | Sets everything that differs, module by module, after making a restore point and exporting current state | Yes |
| Report | Writes a dated report (what was checked, what passed, what changed) into the repo | No |
| Rollback | Restores the exported state from a chosen run | Yes |

**Rules for the script**

- Idempotent: running Apply twice changes nothing the second time.
- Every setting has an ID, a reason, the source it comes from (Microsoft baseline, CIS, or your own choice), and the editions it applies to.
- Settings the edition can't enforce are reported as "not supported", never silently skipped.
- Uses built-in tools only: PowerShell, Group Policy (through Microsoft's LGPO tool from the Security Compliance Toolkit), firewall and Defender cmdlets. No third-party "debloat" scripts run blind.
- Each module can run alone, so a breakage can be traced to one module and rolled back.
- Logs every run to the Windows event log and to a file.
- Signed with your own code-signing certificate, so app control can allow the script itself.

**Starting point.** Begin from Microsoft's Windows 11 security baseline (Security Compliance Toolkit), then layer the privacy and lockdown modules below on top.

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
- A GitHub Actions check lints the scripts and runs the tests on each push.
- Tailscale access rules and RustDesk settings live outside the laptop, but a copy of each is kept here so the repo describes the whole setup.

**Bootstrap on a clean install:** install Git with winget, clone the repo, run Audit, then Apply. App control and firewall rules for Git and GitHub are part of the first Apply, so the laptop can always pull its own config.

## Module 1: Platform security

Goal: the hardware and core OS protections are on before anything else.

| Area | Setting |
| --- | --- |
| Accounts | Local accounts only, no Microsoft account sign-in. Daily work in a standard account; a separate admin account used only to install or change things. Built-in Administrator and Guest disabled. |
| UAC | Always prompt for credentials (not just a yes/no click), including on the secure desktop |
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

Each rule starts in audit mode for a week so you can see what it would block, then moves to block.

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
