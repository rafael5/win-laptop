# Clean install of Windows 11 Pro, then rebuild from the repo

Decision 0005. Wipes the laptop completely; nothing is carried over. After step 4 everything is done by `scripts/Invoke-Rebuild.ps1` (rebuild module spec), run from an administrator Windows Terminal.

## 1. Before the wipe (on the old Windows)

1. **USB installer:** plug in a USB drive of 8 GB or more (it will be erased). Download the Media Creation Tool from Microsoft's Windows 11 download page and create a USB installer.
2. **Answer file:** copy `config/install/autounattend.xml` from this repo to the root of the USB drive. It sets up the local account `rafael` offline and skips the Microsoft account screens.
3. **Secure Boot on:** restart, press F2 for BIOS setup, Boot Configuration > Secure Boot > Enable, save. BitLocker is off on the old install, so no recovery key is needed.
4. **Desktop screenshots** (desktop module spec): desktop, Start menu and taskbar, saved in `docs/desktop/` and committed. The Rainmeter layout is already in the repo.
5. **Have to hand:** Wi-Fi password, and sign-ins for GitHub, Tailscale and Proton Pass (on your phone or another machine), plus the StartAllBack licence if you buy it now.

## 2. Install

1. With the USB drive in, restart and press **F12** for the one-time boot menu; choose the USB drive.
2. Choose **Windows 11 Pro** and **"I don't have a product key"**. The licence activates from the laptop's digital licence once online (Windows 10 Pro retail was activated, checked 2026-12-12).
3. Choose **Custom: install Windows only**. Delete every partition on the internal disk (Disk 0) and install to the unallocated space. This erases everything on the laptop.
4. The answer file finishes setup and signs in as `rafael`, which has **no password yet**. Set one at once: Ctrl+Alt+Del > Change a password (Windows also asks at the next sign-in). Keep it in Proton Pass.

## 3. First checks

In Windows Terminal opened with **Run as administrator**:

```powershell
winver
Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" | Select-Object Name, LicenseStatus
Confirm-SecureBootUEFI
manage-bde -status C:
```

- winver shows Windows 11; LicenseStatus is 1 once online.
- Confirm-SecureBootUEFI returns True.
- BitLocker may switch itself on (automatic device encryption). Leave it; the hardening module decides how it is set up and where the recovery key is kept. Never put the recovery key in this repo.
- Connect to Wi-Fi and run Windows Update (Settings) until nothing is left.

## 4. Bootstrap the repo

```powershell
winget install --id Git.Git -e --source winget
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
New-Item -ItemType Directory -Force -Path "$HOME\git\rafael5" | Out-Null
git clone https://github.com/rafael5/win-laptop.git "$HOME\git\rafael5\win-laptop"
Set-Location "$HOME\git\rafael5\win-laptop"
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
```

## 5. Rebuild with scripts

Each step: run it without `-Apply` first and read what it will change, then run it with `-Apply`, then once more without `-Apply` to check. In the same administrator window:

| # | Command | What it does |
| --- | --- | --- |
| 5.1 | `.\scripts\Invoke-Rebuild.ps1 -Step Apps` | Installs Windows Terminal, PowerShell 7, Claude Code, Git, VS Code, WSL, Tailscale, RustDesk, 7-Zip, Proton Pass, Dell Command \| Update, StartAllBack and Rainmeter; removes the bundled extras |
| 5.2 | `.\scripts\Invoke-Rebuild.ps1 -Step Firmware` | BIOS and driver updates from Dell (restart afterwards if it says so) |
| 5.3 | (by hand, once) | Open StartAllBack: enter the licence; Windows 10 Start menu and taskbar; taskbar **at the top, small icons**. Then `-Step Desktop -Export`, check `git diff`, commit and push |
| 5.4 | `.\scripts\Invoke-Rebuild.ps1 -Step Desktop` | Desktop settings, StartAllBack settings, Rainmeter layout (quit Rainmeter first). Sign out and back in afterwards |
| 5.5 | `.\scripts\Invoke-Rebuild.ps1 -Step Terminal` | Windows Terminal: PowerShell 7 as default, dark, settings from the repo |
| 5.6 | `.\scripts\Invoke-Rebuild.ps1 -Step VSCode` | VS Code extensions: WSL, Remote - SSH, PowerShell |
| 5.7 | `.\scripts\Invoke-Rebuild.ps1 -Step Wsl` | WSL settings, Ubuntu 24.04 (asks for a Linux user name and password), then the vista-forge VistA setup inside Ubuntu (sudo asks for that password; about 9 GB download). If it says to restart, restart and run it again |
| 5.8 | `.\scripts\Invoke-Rebuild.ps1 -Step VistaForge` | The vista-forge toolkit on Windows (`m`, `v`) and its VS Code extensions: M Language Tools, VistA Compass, VistA Atlas |
| 5.9 | Hardening module | Minimal telemetry, accounts, firewall, app control in audit mode first (hardening spec). To be written once the base install works |

Every run is logged in `%ProgramData%\win-laptop\logs`.

## 6. Afterwards

1. Sign in to Tailscale as a new device; remove the old laptop's entry in the Tailscale admin console.
2. Make new SSH keys for this laptop; add them to GitHub and Mint, and revoke the old laptop's keys.
3. In VS Code, run **WSL: Connect to WSL** and install the toolkit's extensions in that window too (toolkit's WINDOWS-VISTA-DEV.md, "Your editor").
4. Capture an inventory and compare it with the old baseline:

```powershell
.\scripts\Invoke-Inventory.ps1 -Mode Capture -Label after-clean-install -UserName rafael -WslDistro "Ubuntu-24.04"
.\scripts\Invoke-Inventory.ps1 -Mode Diff -From baseline-0 -To after-clean-install
```

Commit the capture and the diff report. `baseline-0` stays as the record of the old install.
