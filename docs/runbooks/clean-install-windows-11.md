# Clean install of Windows 11 Pro, then rebuild from the repo

Decision 0005. Wipes the laptop completely; nothing is carried over. After step 4 everything is done by `scripts/Invoke-Rebuild.ps1` (rebuild module spec), run from an administrator Windows Terminal.

## 1. Before the wipe (on the old Windows)

1. **USB installer:** done 2026-12-12 (32 GB stick, label ESD-USB, Windows 11 with Pro). If the Media Creation Tool fails with 0x80070057-0xA001B, wipe the stick (Clear-Disk, one FAT32 MBR partition) and run it again.
2. **Answer file:** done 2026-12-12: `config/install/autounattend.xml` is on the root of the stick (checked identical to the repo copy). It sets up the local account `rafael` offline and skips the Microsoft account screens.
3. **Secure Boot on:** done 2026-12-12 (F2 BIOS setup, Boot Configuration > Secure Boot > Enable; `Confirm-SecureBootUEFI` returns True, firmware UEFI, BIOS 1.54.0). Windows then started automatic device encryption on C: with no key protectors, so there is no recovery key and nothing is locked; the wipe at step 2.3 removes it. Stick re-checked just before the install: present as ESD-USB, `autounattend.xml` identical to the repo copy.
4. **Desktop screenshots:** done (`docs/desktop/`).
5. **Have to hand:** Wi-Fi password, and sign-ins for GitHub, Tailscale and Proton Pass (on your phone or another machine), plus the StartAllBack licence if you buy it now.

## 2. Install

1. With the USB drive in, restart and press **F12** for the one-time boot menu; choose the USB drive.
2. Choose **Windows 11 Pro** and **"I don't have a product key"**. The licence activates from the laptop's digital licence once online (Windows 10 Pro retail was activated, checked 2026-12-12).
3. Choose **Custom: install Windows only**. Delete every partition on the internal disk (Disk 0) and install to the unallocated space. This erases everything on the laptop.
4. The answer file finishes setup and signs in as `rafael`, which has **no password yet**. Set one at once: Ctrl+Alt+Del > Change a password (Windows also asks at the next sign-in). Keep it in Proton Pass. If setup instead asks for a Microsoft account, the answer file was not read: see "Setup made a Microsoft account" at the end.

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

If `winget` is "not recognized" (right after setup, App Installer may not be registered yet), run `Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe` and try again. The repo is private: `git clone` opens a GitHub sign-in window.

```powershell
winget install --id Git.Git -e --source winget
$env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' + [Environment]::GetEnvironmentVariable('Path', 'User')
New-Item -ItemType Directory -Force -Path "$HOME\git\rafael5" | Out-Null
git clone https://github.com/rafael5/win-laptop.git "$HOME\git\rafael5\win-laptop"
Set-Location "$HOME\git\rafael5\win-laptop"
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
git config --global user.name "Rafael Richards"
git config --global user.email "you@example.com"
```

The last two lines give Git the author identity the repo's commits use; without them `git commit` stops with "Author identity unknown".

## 5. Rebuild with scripts

Each step: run it without `-Apply` first and read what it will change, then run it with `-Apply`, then once more without `-Apply` to check. Use Windows PowerShell 5.1 (Terminal's default tab) as administrator, not PowerShell 7: in 7 the Apps step's Store-app check fails ("Class not registered"), so the script refuses to run there. Claude Code's shell is PowerShell 7, so from Claude run steps as `powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& .\scripts\Invoke-Rebuild.ps1 -Step Apps"` (not `-File`, which leaves `$PSScriptRoot` empty in 5.1). Claude Code and VS Code install per user: every account that needs them runs step 5.1 itself. Windows blocks scripts by default, so in every new window (after a restart, for example) first run:

```powershell
Set-Location "$HOME\git\rafael5\win-laptop"; Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
```

| # | Command | What it does |
| --- | --- | --- |
| 5.1 | `.\scripts\Invoke-Rebuild.ps1 -Step Apps` | Installs Windows Terminal, PowerShell 7, Claude Code, Git, GitHub CLI, VS Code, WSL, Tailscale, RustDesk, 7-Zip, Proton Pass, Dell Command \| Update, StartAllBack and XMeters; removes the bundled extras |
| 5.2 | `.\scripts\Invoke-Rebuild.ps1 -Step Firmware` | BIOS and driver updates from Dell (restart afterwards if it says so) |
| 5.3 | `.\scripts\Invoke-Rebuild.ps1 -Step Desktop` | Desktop settings. Sign out and back in afterwards |
| 5.4 | `.\scripts\Invoke-Rebuild.ps1 -Step Wsl` | Ubuntu 24.04 (asks for a Linux user name and password), then the vista-forge VistA setup inside it (sudo asks for that password; about 9 GB download). If it says to restart, restart and run it again |
| 5.5 | `.\scripts\Invoke-Rebuild.ps1 -Step VistaForge` | The vista-forge toolkit on Windows (`m`, `v`) and its VS Code extensions |
| 5.6 | By hand, once | **StartAllBack:** enter the licence; Windows 10 Start menu and taskbar; taskbar at the top, small icons. **XMeters:** right-click the taskbar > Toolbars > XMeters. **Folder toolbars:** right-click the taskbar > Toolbars > New toolbar, once each for `C:\Users\rafael`, `C:\Users\rafael\Desktop` and `\\wsl.localhost\Ubuntu-24.04\home\rafael` (after step 5.4, with Ubuntu running). **Windows Terminal:** Settings > Default profile > PowerShell. **VS Code:** turn on Settings Sync |
| 5.7 | Hardening module | Minimal telemetry, accounts, firewall, app control in audit mode first (hardening spec). Written once the base install works |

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

## If something goes wrong

- **Read this runbook** on GitHub from your phone or Mint while the laptop is being wiped (github.com/rafael5/win-laptop, signed in: the repo is private).
- **A rebuild step fails:** read its message, fix the cause, run the same step again. Every step checks first and only does what is still missing.
- **Setup fails or Windows won't start:** boot the USB drive again (F12) and start over from step 2. Nothing of value is on the laptop, so a second install costs only time.
- **No going back to Windows 10:** the old install is erased at step 2.3. That is accepted (decision 0005).
- **Setup made a Microsoft account** (the answer file was not read; the profile folder is named from the email, e.g. `C:\Users\rmric`): don't rename the account or its folder. From that account, in an admin Windows PowerShell, create the local admin `rafael` with no password, which must be changed at first sign-in: `New-LocalUser -Name rafael -FullName Rafael -NoPassword; Add-LocalGroupMember -Group Administrators -Member rafael; net user rafael /logonpasswordchg:yes`. Sign in as `rafael`, set the password, and go on from step 4 (skip the Git install if it is already there) and step 5.1 again (for the per-user apps). Once `rafael` works, delete the Microsoft account and its profile (Settings > Accounts > Other users > Remove).
- **Not activated after a day online:** Settings > System > Activation > Troubleshoot; the retail digital licence belongs to this hardware.
