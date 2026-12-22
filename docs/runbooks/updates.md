# Updates: Windows, Dell BIOS and drivers

Keeping Windows and the Dell firmware current. Windows Update by hand in Settings; Dell updates by rebuild step **Firmware**.

| | |
| --- | --- |
| Config | none (feature update deferral of 60 days is a hardening setting, HRD-P09 and HRD-P10) |
| Admin | yes |
| Needs | apps installed (Dell Command \| Update comes from `apps.md`) |
| Spec | rebuild module spec; dev environment spec, Phase 4 (host settings) |

## Windows Update

Microsoft supports only Windows Update itself on an unmanaged PC: there is no supported command-line installer, and none is added (CLAUDE.md rule 6). It installs on its own; your part is the restart.

1. Open it: `Start-Process ms-settings:windowsupdate`, or Settings > Windows Update.
2. **Check for updates**, install, restart; repeat until nothing is left (a new install takes two or three rounds).
3. Skip **Optional updates** unless one fixes a problem you have; Dell drivers come from step Firmware below.
4. **Active hours (by hand, once):** Advanced options > Active hours > **Manually**, **07:00 to 01:00** (the 18-hour maximum). Update restarts then happen only between 01:00 and 07:00.

**After an update restart** Windows signs `rafael` in again by itself and locks (a Windows default, seen on 2026-12-13): the task `Start Ubuntu` runs, so RustDesk, SSH on port 22 and Ubuntu on port 2222 all answer, and RustDesk shows the lock screen. After any other restart (Start menu, power cut) the laptop waits at the sign-in screen: RustDesk and port 22 answer; sign in once through RustDesk to start Ubuntu and port 2222 (decision 0010: Ubuntu does not start at boot).

**After a feature update** (yearly, deferred 60 days): run `.\scripts\Invoke-Rebuild.ps1 -Step All`. Feature updates may turn some settings back on; re-apply the steps that show `[change]`.

The services Windows Update needs (wuauserv, UsoSvc, DoSvc) are on the hardening "never disable" list; downloads come from Microsoft only (no peer sharing).

## Dell BIOS and drivers (step Firmware)

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Firmware
.\scripts\Invoke-Rebuild.ps1 -Step Firmware -Apply
Restart-Computer
```

The check scans and lists the updates (needs admin, also for the scan); `-Apply` installs them without restarting, suspending BitLocker for one restart if it is on. Restart when it says so.

## Apps

`pc-upgrade` lists what winget would upgrade; `pc-upgrade -Apply` (in an admin window) runs `winget upgrade --all`, and updates Defender's signatures (`health.md`). It can't upgrade the per-user apps (the terminal tools and Claude Code), which winget won't upgrade from an administrator window: `winget upgrade --all` in a normal window. The links winget makes there can't be started from an SSH session; the PowerShell 7 profile re-makes them at the next sign-in (decision 0026). It leaves Windows Update alone (decision 0023): `pc-updates` shows what Windows Update has waiting and whether a restart is due; then open it as above. Then run `pc-drift`: an update can put a setting back. RustDesk is not in winget; after reinstalling it with step Apps, run the Harden check (`hardening.md`): its installer may re-open its firewall rule.

**PWAsForFirefox runtime** (by hand, in a normal window; not covered by `pc-upgrade`): the web apps run in their own copy of Firefox in `%APPDATA%\FirefoxPWA\runtime`. Firefox updates itself and winget updates `firefoxpwa`, but nothing updates that copy. Compare the two versions:

```powershell
(Get-Item "$env:APPDATA\FirefoxPWA\runtime\firefox.exe").VersionInfo.ProductVersion
(Get-Item "$env:ProgramFiles\Mozilla Firefox\firefox.exe").VersionInfo.ProductVersion
```

If the runtime is older, close the web apps and run `firefoxpwa runtime install`: it downloads the latest Firefox and modifies it again. Do it after each `pc-upgrade`, or when Firefox shows a new version.
