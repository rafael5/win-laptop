# Clean install of Windows 11 Pro, then rebuild from the repo

Decision 0005. Wipes the laptop completely; nothing is carried over. After step 4 everything is done by `scripts/Invoke-Rebuild.ps1` (rebuild module spec).

This is the procedure as it was run on 2026-12-12 (Dell Latitude 5320, Windows 11 Pro 26H2, build 26300), with what actually happened noted at each step. Follow it as written to do it again.

## Status

| Step | State |
| --- | --- |
| 1 to 4, 5.1 to 5.5 | Done 2026-12-12 |
| 3 Windows Update | To do |
| 5.8 Ssh | Done 2026-12-13 |
| 5.6 By hand, 5.7 Harden, 6 Afterwards | To do (widgets in 5.6 done) |

## 1. Before the install

1. **USB installer:** Microsoft's Media Creation Tool, Windows 11, on a stick of 8 GB or more (used: 32 GB, label ESD-USB). If the tool fails with 0x80070057-0xA001B, wipe the stick (`Clear-Disk`, one FAT32 MBR partition) and run it again.
2. **Answer file:** copy `config/install/autounattend.xml` to the root of the stick and check it is identical to the repo copy. It is meant to create the local account `rafael` offline and skip the Microsoft account screens. On 2026-12-12 setup ignored it (see step 2.4).
3. **Secure Boot on:** F2 at power-on > BIOS setup > Boot Configuration > Secure Boot > Enable. Check in Windows: `Confirm-SecureBootUEFI` returns True. Turning it on started automatic device encryption on C: with no key protectors, so there was no recovery key; the wipe removes it.
4. **Have to hand:** Wi-Fi password, a Microsoft account (in case setup asks for one), and sign-ins for GitHub, Tailscale and Proton Pass (on your phone or another machine), plus the StartAllBack licence.

## 2. Install

1. With the stick in, restart and press **F12** for the one-time boot menu; choose the USB drive.
2. Choose **Windows 11 Pro** and **"I don't have a product key"**. The licence activates from the laptop's digital licence once online.
3. Choose **Custom: install Windows only**. Delete every partition on the internal disk (Disk 0) and install to the unallocated space. This erases everything on the laptop.
4. **The account.** If the answer file is read, setup signs in as `rafael` with **no password**: set one at once (Ctrl+Alt+Del > Change a password) and keep it in Proton Pass. What happened on 2026-12-12: setup ignored the answer file and made you sign in with a Microsoft account, whose profile folder is named from the email (`C:\Users\rmric`). Don't rename that account or its folder. Instead:
   1. In that account, open an admin Windows PowerShell and create the local admin `rafael` with no password, which must be changed at first sign-in:
      ```powershell
      New-LocalUser -Name rafael -FullName Rafael -NoPassword
      Add-LocalGroupMember -Group Administrators -Member rafael
      net user rafael /logonpasswordchg:yes
      ```
   2. Sign out, sign in as `rafael`, set the password and keep it in Proton Pass.
   3. Do steps 3 onward as `rafael`. Once `rafael` works, remove the Microsoft account and its profile: Settings > Accounts > Other users > Remove. Only `C:\Users\rafael` and `C:\Users\Public` should be left.

## 3. First checks

In Windows Terminal opened with **Run as administrator**:

```powershell
winver
Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" | Select-Object Name, LicenseStatus
Confirm-SecureBootUEFI
manage-bde -status C:
```

- winver shows Windows 11; LicenseStatus is 1 once online. If it still isn't activated after a day online: Settings > System > Activation > Troubleshoot.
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

Each step: run it without `-Apply` first and read what it will change, then run it with `-Apply`, then once more without `-Apply` to check. Every step checks first and only does what is still missing, so a failed or interrupted step is fixed by running it again.

Use **Windows PowerShell 5.1** (Terminal's default tab) **as administrator**, not PowerShell 7: in 7 the Apps step's Store-app check fails ("Class not registered"), so the script refuses to run there. Claude Code's shell is PowerShell 7, so from Claude run steps as `powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "& .\scripts\Invoke-Rebuild.ps1 -Step Apps"` (not `-File`, which leaves `$PSScriptRoot` empty in 5.1). Windows blocks scripts by default, so in every new window (after a restart, for example) first run:

```powershell
Set-Location "$HOME\git\rafael5\win-laptop"; Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force
```

Each block below runs the check, applies, then checks again. Paste a block into the admin window after the line above.

### 5.1 Apps

Installs Windows Terminal, PowerShell 7, Claude Code, Git, GitHub CLI, VS Code, WSL, Tailscale, RustDesk, 7-Zip, Proton Pass, Dell Command | Update, StartAllBack and XMeters; removes the bundled extras.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Apps
.\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Apps
```

What happened: done as `rafael`. Claude Code and VS Code install per user, so run this step again in any account that needs them. The check lists Ubuntu as `[other]` until step 5.4.

### 5.2 Firmware

BIOS and driver updates from Dell. Restart afterwards if it says so.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Firmware
.\scripts\Invoke-Rebuild.ps1 -Step Firmware -Apply
Restart-Computer
```

What happened: done. The scan found 8 Dell driver and app updates and no BIOS update (BIOS 1.54.0 was current); applied, then restarted.

### 5.3 Desktop

Desktop settings (desktop module spec). Sign out and back in afterwards.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Desktop
.\scripts\Invoke-Rebuild.ps1 -Step Desktop -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Desktop
```

What happened: done. Most settings already matched; `-Apply` set dark mode (DSK-05a, DSK-05b). The widgets policy (then DSK-06a) failed with "Attempted to perform an unauthorized operation" even as administrator, likely blocked by the User Choice Protection Driver; it moved to step 5.6. Dark mode was later found switched back to light; if the check shows DSK-05a or DSK-05b as `[change]`, run the `-Apply` line again.

### 5.4 Wsl

Copies `.wslconfig`, installs Ubuntu 24.04 (asks for a Linux user name and password: use `rafael`), writes `/etc/wsl.conf`, then runs the vista-forge VistA setup inside it (sudo asks for that password; about 9 GB download). If it says to restart, restart and run the `-Apply` line again.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Wsl
.\scripts\Invoke-Rebuild.ps1 -Step Wsl -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Wsl
```

What happened: done. The first VistA setup was cut off while VistA was starting (the build container stopped with exit code 137); running the `-Apply` line again finished it. The check then shows `[ok] VistA (vehu-dev:ready)`.

### 5.5 VistaForge

The vista-forge toolkit on Windows (`m`, `v`) and its VS Code extensions.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step VistaForge
.\scripts\Invoke-Rebuild.ps1 -Step VistaForge -Apply
```

What happened: done, toolkit 0.1.18.

### 5.6 By hand, once

1. **No widgets:** run `gpedit.msc` > Computer Configuration > Administrative Templates > Windows Components > Widgets > **Allow widgets** > **Disabled**. Done 2026-12-13.
2. **StartAllBack:** enter the licence (from Proton Pass); Windows 10 Start menu and taskbar; taskbar at the top, small icons.
3. **XMeters:** right-click the taskbar > Toolbars > XMeters (after StartAllBack).
4. **Folder toolbars:** right-click the taskbar > Toolbars > New toolbar, once for each folder below. Start Ubuntu first for the third one (`wsl -d Ubuntu-24.04` in a Terminal tab).
   ```text
   C:\Users\rafael
   C:\Users\rafael\Desktop
   \\wsl.localhost\Ubuntu-24.04\home\rafael
   ```
5. **Windows Terminal:** Settings > Startup > Default profile > PowerShell > Save.
6. **VS Code:** Accounts (bottom left) > Backup and Sync Settings; sign in.

### 5.7 Harden

Hardening, week 1 (hardening spec): UAC asks for a password, telemetry and AI features off, firewall logging, attack surface reduction rules in audit mode, PowerShell logging. The first line saves the check to the Desktop: it lists the old values, for undoing a setting. Restart afterwards. Firewall enforcement, app control, BitLocker PIN and a standard account follow later.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Harden > "$HOME\Desktop\harden-before.txt"
.\scripts\Invoke-Rebuild.ps1 -Step Harden -Apply
Restart-Computer
```

After the restart, in a new admin window (run the `Set-Location` line first):

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Harden
```

Then check WSL, VS Code, Tailscale and Git still work.
### 5.8 Ssh

SSH from the tailnet into this laptop: Windows on port 22 (lands in Windows PowerShell), Ubuntu on port 2222. Keys only, user `rafael` only, tailnet addresses only. Needs the public key of each machine that may connect in `config/ssh/authorized_keys`, one line each; on minty that is the output of `cat ~/.ssh/id_ed25519.pub`. Ubuntu must be set up (step 5.4). Takes a few minutes the first time (Windows downloads the OpenSSH server).

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Ssh
.\scripts\Invoke-Rebuild.ps1 -Step Ssh -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Ssh
```

Then, on minty, add this to `~/.ssh/config` so the short name goes through Tailscale (the bare name `dell-win11` can resolve to the home Wi-Fi address, which the firewall blocks, and ssh just hangs):

```text
Host dell-win11
  HostName dell-win11.warg-torino.ts.net
  User rafael
```

and test:

```bash
ssh dell-win11 'whoami; $PSVersionTable.PSVersion.ToString()'
ssh -p 2222 dell-win11 'whoami; uname -r'
```

The step also adds the task `Start Ubuntu`, which starts Ubuntu with no window when you sign in, so port 2222 answers whenever you are signed in. To start it without signing out: `Start-ScheduledTask 'Start Ubuntu'`.

What happened: the first `-Apply` set up Windows but failed in Ubuntu ("Could not execute systemctl", `openssh-server` half-configured): the package started sshd on port 22, which Windows sshd already held, as Ubuntu shares the laptop's ports in mirrored networking. The step now writes port 2222 first and keeps the package from starting sshd during install; running the `-Apply` line again finishes a half-configured install. The second `-Apply` worked, but from minty `ssh rafael@dell-win11` hung and `ssh rafael@100.70.87.68` was refused ("not listed in AllowUsers"). Two causes: the name resolved to Tailscale's IPv6 address, which the firewall rules didn't allow; and Windows sshd doesn't match `AllowUsers rafael@100.64.0.0/10`. The configs now say `AllowUsers rafael`, and both firewall rules allow Tailscale IPv4 and IPv6; run the `-Apply` line again. After that, `ssh rafael@dell-win11` still hung on minty (the short name did not resolve to Tailscale) and `ssh rafael@dell-win11.warg-torino.ts.net` worked; hence the `~/.ssh/config` entry above.
## 6. Afterwards

1. Sign in to Tailscale as a new device; remove the old laptop's entry in the Tailscale admin console.
2. Make new SSH keys for this laptop; add them to GitHub and Mint, and revoke the old laptop's keys.
3. In VS Code, run **WSL: Connect to WSL** and install the toolkit's extensions in that window too (toolkit's WINDOWS-VISTA-DEV.md, "Your editor").
4. Final check, in an admin window after the `Set-Location` line: every line should be `[ok]`.

```powershell
'Apps', 'Firmware', 'Desktop', 'Wsl', 'VistaForge', 'Harden', 'Ssh' | ForEach-Object { .\scripts\Invoke-Rebuild.ps1 -Step $_ }
```

## If something goes wrong

- **Read this runbook** on GitHub from your phone or Mint while the laptop is being wiped (github.com/rafael5/win-laptop, signed in: the repo is private).
- **A rebuild step fails or is interrupted:** read its message, fix the cause, run the same step again.
- **Setup fails or Windows won't start:** boot the USB drive again (F12) and start over from step 2. Nothing of value is on the laptop, so a second install costs only time.
