# Clean install of Windows 11 Pro, then rebuild from the repo

Decision 0005. Wipes the laptop completely; nothing is carried over. Everything after step 4 is done by scripts in this repo, run from an administrator Windows Terminal (PowerShell).

## 1. Before the wipe (on the old Windows)

1. **USB installer:** plug in a USB drive of 8 GB or more (it will be erased). Download the Media Creation Tool from Microsoft's Windows 11 download page and create a USB installer.
2. **Local account:** Windows 11 setup pushes a Microsoft account, and the workarounds change between releases. Copy the repo's answer file to the root of the USB drive, which sets up a local account `rafael` offline. (`config/install/autounattend.xml` is still to be written; see the script table below.)
3. **Secure Boot on:** restart, press F2 for BIOS setup, Boot Configuration > Secure Boot > Enable, save. BitLocker is off on the old install, so no recovery key is needed.
4. **Have to hand:** Wi-Fi password, and sign-ins for GitHub, Tailscale and Proton Pass (on your phone or another machine).

## 2. Install

1. With the USB drive in, restart and press **F12** for the one-time boot menu; choose the USB drive.
2. Choose **Windows 11 Pro** and **"I don't have a product key"**. The licence activates from the laptop's digital licence once online (Windows 10 Pro retail was activated, checked 2026-12-12).
3. Choose **Custom: install Windows only**. Delete every partition on the internal disk (Disk 0) and install to the unallocated space. This erases everything on the laptop.
4. Setup: stay offline until the desktop appears, create the local account `rafael` (or let the answer file do it), and turn every privacy and "tailored experience" option off.

## 3. First checks

In an administrator PowerShell:

```powershell
winver
Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" | Select-Object Name, LicenseStatus
Confirm-SecureBootUEFI
manage-bde -status C:
```

- winver shows Windows 11; LicenseStatus is 1 once online.
- Confirm-SecureBootUEFI returns True.
- BitLocker may switch itself on (automatic device encryption). Leave it; the hardening scripts decide how it is set up and where the recovery key is kept. Never put the recovery key in this repo.
- Connect to Wi-Fi and run Windows Update until nothing is left.

## 4. Bootstrap the repo

```powershell
winget install --id Git.Git -e --source winget
New-Item -ItemType Directory -Force -Path "$HOME\git\rafael5" | Out-Null
git clone https://github.com/rafael5/win-laptop.git "$HOME\git\rafael5\win-laptop"
Set-Location "$HOME\git\rafael5\win-laptop"
```

## 5. Rebuild with scripts

Run in order. Each script is read-only by default where it can be, says what it changes, and is in the repo with its spec.

| Step | Script | Does | Status |
| --- | --- | --- | --- |
| 5.1 | `config/install/autounattend.xml` | Offline local-account setup, no Microsoft account | to write (before the wipe) |
| 5.2 | Install apps | Installs everything in `config/apps.json` (Windows Terminal, PowerShell 7, Claude Code, Git, VS Code, WSL, Tailscale, RustDesk, 7-Zip, Proton Pass, Dell Command \| Update, StartAllBack, Rainmeter); removes bundled extras marked remove in `config/apps-decisions.json` | to write |
| 5.2a | Desktop | Desktop module: Windows 10 look with StartAllBack (taskbar at the top, small icons), desktop settings, Rainmeter layout | to write |
| 5.3 | Drivers and firmware | Runs Dell Command \| Update for BIOS and driver updates (brings back the Intel graphics and Thunderbolt companions) | to write |
| 5.4 | Terminal and shell | Windows Terminal settings and PowerShell profile from `config/` | to write |
| 5.5 | WSL and VistA | Installs Ubuntu under WSL, runs the Linux-side setup from the dev environment spec, installs VistA | to write |
| 5.6 | VS Code and vista-forge | Installs the latest vista-forge toolkit release (checksum-verified) and its VS Code extensions: VistA Compass, VistA Atlas, M Language Tools | to write |
| 5.7 | Hardening | Audit, then Apply: minimal telemetry, accounts, firewall, app control in audit mode first (hardening spec) | to write |

## 6. Afterwards

1. Join Tailscale as a new device; remove the old laptop's entry in the Tailscale admin console.
2. Make new SSH keys for this laptop; add them to GitHub and Mint, and revoke the old laptop's keys.
3. Capture an inventory and compare it with the old baseline:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
.\scripts\Invoke-Inventory.ps1 -Mode Capture -Label after-clean-install -UserName rafael -WslDistro "Ubuntu"
.\scripts\Invoke-Inventory.ps1 -Mode Diff -From baseline-0 -To after-clean-install
```

Commit the capture and the diff report. `baseline-0` stays as the record of the old install.
