# Upgrade the laptop to Windows 11 Pro in place

> **Superseded 2026-12-12 by decision 0005:** the laptop is wiped and installed clean instead. Use `clean-install-windows-11.md`. Kept for the record; steps 1 and 2 were done (readiness passed; no backup needed).

Keeps apps, files and settings. Decision 0004. Run the PowerShell commands in an **administrator** PowerShell window.

## 1. Check readiness

```powershell
Get-Tpm | Select-Object TpmPresent, TpmReady
(Get-ComputerInfo).BiosFirmwareType
Confirm-SecureBootUEFI
Get-PSDrive C | Select-Object @{n='FreeGB';e={[math]::Round($_.Free/1GB)}}
manage-bde -status C:
(Get-CimInstance SoftwareLicensingService).OA3xOriginalProductKey
```

| Check | Need |
| --- | --- |
| TpmPresent, TpmReady | True, True |
| BiosFirmwareType | Uefi (if it says Bios, stop: the disk must be converted to GPT first) |
| Confirm-SecureBootUEFI | False is fine for now (Secure Boot is turned on in step 5); an error means legacy BIOS mode |
| FreeGB | At least 30 |
| manage-bde | Note whether BitLocker is on; if it is, save the recovery key before changing firmware settings |
| Product key | Prints a key: Windows 11 Pro will activate. Never paste the key anywhere. |

## 2. Back up

Copy Documents, Desktop, Pictures and anything else you care about to Mint or a USB drive. Commit any repo work and push.

## 3. Capture the desktop

As in the desktop spec: copy the Rainmeter skins folder and `%APPDATA%\Rainmeter\Rainmeter.ini` into `config/desktop/rainmeter/`, take screenshots of the desktop, Start menu and taskbar into `docs/desktop/`, commit and push.

## 4. Remove unsupported software

Uninstall from Settings > Apps: QuickTime, Adobe Acrobat 9, Adobe CS4 (Bridge and others), CCleaner, Firefox Nightly, WindowBlinds. Review the rest of `reports/baseline-0-review.md` (RFA agent first).

## 5. Update everything

1. Settings > Windows Update: install all updates, restart, repeat until none are left.
2. Install Dell Command | Update (`winget install --id Dell.CommandUpdate -e`), run it, install the BIOS and driver updates it offers.
3. Turn on Secure Boot: restart, press F2 for BIOS setup, Boot Configuration > Secure Boot > Enable, save. If BitLocker is on, suspend it first with `manage-bde -protectors -disable C: -RebootCount 1`.

## 6. Upgrade

1. Settings > Windows Update: if "Upgrade to Windows 11" is offered, choose Download and install.
2. Otherwise download the Windows 11 Installation Assistant from Microsoft's Windows 11 download page and run it.
3. Keep the laptop plugged in. Pause ProtonVPN during the upgrade. Expect about an hour and several restarts.

## 7. Check afterwards

```powershell
winver
Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" | Select-Object Name, LicenseStatus
wsl --list --verbose
```

- winver shows Windows 11; LicenseStatus is 1 (licensed).
- WSL starts Ubuntu; Tailscale, RustDesk, VS Code and Git work.
- Run Windows Update again.
- Capture and compare with the baseline:

```powershell
Set-Location "C:\Users\rafael\git\rafael5\win-laptop"
git pull
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\scripts\Invoke-Inventory.ps1 -Mode Capture -Label after-upgrade -UserName rafael -WslDistro "Ubuntu"
.\scripts\Invoke-Inventory.ps1 -Mode Diff -From baseline-0 -To after-upgrade
```

Commit the capture and the diff report. Keep `C:\Windows.old` (the rollback copy) until everything has worked for a week; Windows removes it after about 10 days.
