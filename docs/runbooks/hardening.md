# Hardening

Security, privacy and power settings, kept to what is practical for an always-on dev laptop at home that is used remotely (decision 0010). Rebuild step **Harden**. Run it last on a new machine; re-run it at any time to put back anything that drifted.

| | |
| --- | --- |
| Config | `config/hardening/settings.json` (every setting, with an ID and a plain description) |
| Admin | yes |
| Needs | everything else set up and tested first: it changes UAC, locking and remote access |
| Spec, decisions | hardening spec ("What -Step Harden sets now"); decisions 0007, 0009, 0010, 0016, 0024 |

## What it sets

| IDs | Group | Settings |
| --- | --- | --- |
| HRD-P | Platform and power | UAC asks for a password; no Microsoft account sign-in; lock after 5 minutes; Remote Desktop and Remote Assistance off; feature updates deferred 60 days; lid on battery hibernates; **on AC power the lid does nothing and the laptop never sleeps** (stays reachable); **Defender blocks potentially unwanted apps**; **`sudo` on, inline** (HRD-P15) |
| HRD-T | Telemetry and AI | Diagnostic data required only; Recall, Copilot and Click to Do off; no ads, tips, web search results, activity history; OneDrive can't sync; Defender never sends samples; Citrix Workspace sends no usage data (decision 0024) |
| HRD-N | Network | LLMNR off; file sharing server and Remote Registry off; firewall logs dropped and allowed connections |
| HRD-A | Attack surface reduction (Defender) | 8 rules **block**: credential stealing from LSASS, vulnerable signed drivers, email attachments, unsigned programs from USB, WMI persistence, Office and Adobe child processes, script downloads. The ransomware rule (HRD-A10) **audits**: it flags the toolkit (below) |
| HRD-L | Logging | PowerShell script block logging; larger event logs |
| HRD-S | Services | 33 unneeded services disabled (decision 0009): network discovery, remote management, printing, Xbox, phone and others; and Citrix Workspace's updater and App Protection (a service and three drivers; decision 0024) |
| (script) | RustDesk firewall | RustDesk's inbound firewall rules allow only Tailscale addresses |

Left out on purpose, with reasons, in decision 0010: BitLocker PIN, firmware password, App Control, outbound firewall allow-list, Sysmon, standard daily account, encrypted DNS, Defender network protection, Ubuntu at boot.

## Run (a new machine, or re-harden at any time)

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Harden > "$HOME\Desktop\harden-before-$(Get-Date -Format yyyyMMdd).txt"
.\scripts\Invoke-Rebuild.ps1 -Step Harden -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Harden
```

- The first line saves the check. Its `[change]` lines hold the old values: the only record for undoing a setting. Save it before every `-Apply` that changes something (on 2026-12-13 it was overwritten and had to be rebuilt from a session log).
- `-Apply` changes only the settings that differ, so re-hardening is always the whole step; nothing else is touched. To look at one group, filter the check: `... -Step Harden | Select-String 'HRD-A'`.
- **Restart** after the first run on a new machine (services, UAC, policies). Later changes to Defender, power or firewall settings take effect at once.

## Verify

After the restart:

1. `.\scripts\Invoke-Rebuild.ps1 -Step Harden`: every line `[ok]`, including the RustDesk rule.
2. WSL, VS Code, Tailscale and Git work; from minty `ssh dell-win11 whoami` and `ssh -p 2222 dell-win11 whoami`; RustDesk from the phone or Mac.
3. Defender and firewall basics (read-only):

   ```powershell
   Get-MpComputerStatus | Select-Object RealTimeProtectionEnabled, IsTamperProtected, AntivirusSignatureAge
   Get-NetFirewallProfile | Format-Table Name, Enabled
   Get-NetConnectionProfile | Format-Table Name, NetworkCategory
   ```

   Real-time protection and Tamper Protection `True`, signatures 0 to 1 days old; all three firewall profiles enabled; the home Wi-Fi **Public** (the stricter profile), Tailscale Private.

## Review the ASR audit log

What the rules blocked (1121) or would have blocked in audit (1122):

```powershell
Get-WinEvent -FilterHashtable @{LogName='Microsoft-Windows-Windows Defender/Operational'; Id=1121,1122} |
  ForEach-Object { $_.TimeCreated; ($_.Message -split "`n" | Select-String 'ID:|Path:|Process Name:') -join "`n" }
```

Rule IDs are the GUIDs in the settings file. One 1121 event at boot is normal (seen at both boots on 2026-12-13): `svchost.exe` reading `lsass.exe`, blocked by the LSASS rule (`9e6c4e1f-...`), with nothing seen to break. **Around 2026-12-20:** if no 1122 event names the ransomware rule (`c1db55ab-...`) on the vista-forge toolkit or other tools you use, set HRD-A10 to `"1"` (and its description to "ASR block: ..."), check, apply, and update this runbook and the hardening spec. Reviewed 2026-12-21: 17 audit events in 7 days named the rule on the toolkit (`m.exe`, `m-iris.exe`, `m-ydb.exe`, `v.exe` starting `cmd.exe` and `powershell.exe`), so blocking would break the toolkit. HRD-A10 stays in audit until a choice is made between keeping it there and blocking with the toolkit folders excluded from this rule.

`pc-security` shows the same events grouped, one line per rule (`health.md`).

If Defender shows a "blocked" notification for something you need, find the rule in the log above and set that rule back to audit (`"2"`) the same way.

## sudo (HRD-P15)

In a normal (not admin) window, `sudo <command>` runs that one command as administrator in the same window, after the UAC password prompt (decision 0016):

```powershell
sudo powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Invoke-Rebuild.ps1 -Step Harden -Apply
sudo pwsh          # a whole admin PowerShell 7 session in this window; exit to drop back
```

- Give sudo a program, not a script: `sudo powershell ... -File <script>` works the same from cmd, Windows PowerShell 5.1 and PowerShell 7, and needs no execution-policy line first (used for step Apps on 2026-12-20).

- Over SSH it isn't needed: an SSH session of `rafael` (an administrator) is already elevated.
- Without sudo, `Start-Process pwsh -Verb RunAs` opens a new admin window.
- Check the mode with `sudo config`: "Inline mode" is what HRD-P15 sets.

## Undo a setting

1. Take its entry out of `config/hardening/settings.json` (or change its value).
2. Set the old value from the saved check by hand in an admin window, for example a service (2 automatic, 3 manual) as in decision 0009:

   ```powershell
   Set-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Services\Spooler' -Name Start -Value 2
   ```

3. Restart if it is a service. Commit the change with the reason.

## Watch out

- Printing is off (Print Spooler disabled, so Print to PDF too), and the laptop no longer shows up in other PCs' Network folder. Both are on purpose; turning one back on is "Undo a setting".
- A RustDesk install or update re-opens its firewall rule to every address: the check shows `[change] RustDesk Service: from the tailnet only`; run `-Apply`.
- A test fails if the settings file ever disables a service that SSH, Tailscale, WSL, RustDesk or networking needs (list in the hardening spec).
- Distributed Link Tracking (TrkWks) can't be disabled from a script (its key isn't writable by administrators); it is left alone.

## Lessons (2026-12-13)

- After the first apply and restart, all checks were `[ok]` and remote access kept working.
- One ASR audit event in the first half day: `svchost.exe` reading `lsass.exe` at boot, normal Windows behaviour; so 8 rules moved to block early. The ransomware rule waits, as it can block new unsigned programs such as the toolkit.
- After the Windows Update restart the same day, all checks were `[ok]` again and RustDesk and SSH from minty (both ports) worked; the `svchost.exe` event came back as a block (1121).
- PUA protection was in audit mode by default and wasn't in the repo; HRD-P14 now blocks.
- The lid on AC power defaulted to sleep, which would take the laptop off the tailnet; HRD-P12 and HRD-P13 fix it.
- 2026-12-21: Citrix Workspace trimmed (decision 0024): HRD-T36 to T39 (its telemetry) and HRD-S34 to S38 (its updater and App Protection). The check before `-Apply` showed exactly those 9 lines `[change]`; the apply, a restart and a VA desktop test are still to do (README, Routine). If the VA desktop ever refuses to open over App Protection, set HRD-S35 to S38 back to 3. A Citrix upgrade may turn them back on: `pc-drift`, then re-apply.
- 2026-12-15: `sudo` was found already on in "Force New Window" mode (`Enabled` = 1), set outside the repo; HRD-P15 now records it, in inline mode (decision 0016).
