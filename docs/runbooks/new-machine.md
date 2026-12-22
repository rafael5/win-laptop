# New machine: clean install, then rebuild from the repo

For a new laptop (migration) or a wiped one (decisions 0002, 0005). Nothing is carried over: Windows is installed clean, and this repo rebuilds everything else. Written from the first run on 2026-12-12 and 13 (Dell Latitude 5320, Windows 11 Pro 26H2, build 26300), in the order that avoids the mistakes made then.

Read it on GitHub from your phone or minty while the laptop is wiped (github.com/rafael5/win-laptop, signed in: the repo is private). On a different model, the Dell-specific parts are the BIOS keys (F2, F12) and step Firmware.

## 1. Before the install

1. **USB installer:** Microsoft's Media Creation Tool, Windows 11, on a stick of 8 GB or more. **Watch out:** if the tool fails with 0x80070057-0xA001B, wipe the stick (`Clear-Disk`, one FAT32 MBR partition) and run it again.
2. **Answer file:** copy `config/install/autounattend.xml` to the root of the stick. It is meant to create the local account `rafael` offline and skip the Microsoft account screens. **Watch out:** on 2026-12-12 setup ignored it; 2.4 covers both cases.
3. **Secure Boot on:** F2 at power-on > BIOS setup > Boot Configuration > Secure Boot > Enable. Turning it on may start automatic device encryption with no recovery key saved; the wipe removes it.
4. **Have to hand:** Wi-Fi password, a Microsoft account (in case setup insists on one), sign-ins for GitHub, Tailscale and Proton Pass (on your phone or another machine), the StartAllBack licence.
5. **Migrating from an old laptop:** in the Tailscale admin console, note the old machine's name; it is removed in `remote-access.md`. Personal data comes back from the restic backup (backup and restore spec).

## 2. Install

1. With the stick in, restart and press **F12** for the one-time boot menu; choose the USB drive.
2. Choose **Windows 11 Pro** and **"I don't have a product key"**. The licence activates from the laptop's digital licence once online.
3. Choose **Custom: install Windows only**. Delete every partition on the internal disk (Disk 0) and install to the unallocated space. This erases everything on the laptop.
4. **Device name and account.**
   - If setup asks for a device name, enter **`dell-win11`**. Tailscale, SSH and RustDesk clients use this name.
   - If the answer file is read, setup signs in as `rafael` with **no password**: set one at once (Ctrl+Alt+Del > Change a password) and keep it in Proton Pass.
   - **Watch out:** if setup ignores the answer file and makes you sign in with a Microsoft account, its profile folder is named from the email (`C:\Users\rmric` last time). Don't rename that account or its folder. Instead:
     1. In that account, open an admin Windows PowerShell and create the local admin `rafael`, whose password is set at first sign-in:
        ```powershell
        New-LocalUser -Name rafael -FullName Rafael -NoPassword
        Add-LocalGroupMember -Group Administrators -Member rafael
        net user rafael /logonpasswordchg:yes
        ```
     2. Sign out, sign in as `rafael`, set the password and keep it in Proton Pass.
     3. Do everything from section 3 on as `rafael`. Once `rafael` works, remove the Microsoft account and its profile: Settings > Accounts > Other users > Remove. Only `C:\Users\rafael` and `C:\Users\Public` should be left.

## 3. First checks and Windows Update

In Windows Terminal opened with **Run as administrator**:

```powershell
winver
$env:COMPUTERNAME
Get-CimInstance SoftwareLicensingProduct -Filter "PartialProductKey IS NOT NULL AND Name LIKE 'Windows%'" | Select-Object Name, LicenseStatus
Confirm-SecureBootUEFI
manage-bde -status C:
```

- winver shows Windows 11; LicenseStatus is 1 once online. If it still isn't activated after a day online: Settings > System > Activation > Troubleshoot.
- The computer name is `DELL-WIN11`. If not: `Rename-Computer -NewName dell-win11`, then restart, before Tailscale is installed.
- Confirm-SecureBootUEFI returns True.
- BitLocker may switch itself on (automatic device encryption). Leave it as it is: a startup PIN is left out on purpose (decision 0010). Never put a recovery key in this repo.
- Connect to Wi-Fi and run Windows Update until nothing is left (`updates.md`, "Windows Update").

## 4. Bootstrap the repo

**Watch out:** if `winget` is "not recognized" (right after setup, App Installer may not be registered yet), run `Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe` and try again. The repo is private: `git clone` opens a GitHub sign-in window.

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

The last two lines give Git the author identity the repo's commits use (put in your real address); without them `git commit` stops with "Author identity unknown".

## 5. Rebuild, component by component

From here on, each part is its own runbook, run in this order (each needs the ones before it). How to run a step is in the [runbooks README](README.md#how-to-run-a-step).

| Order | Runbook | Notes for a new machine |
| --- | --- | --- |
| 1 | [`apps.md`](apps.md) | Everything else needs these apps. `-Apply` twice: admin window, then a normal one |
| 2 | [`remote-access.md`](remote-access.md) | Tailscale and RustDesk early, so remote help works for the rest |
| 3 | [`updates.md`](updates.md) | Dell BIOS and drivers; restart |
| 4 | [`desktop.md`](desktop.md) | Script, then the by-hand desktop parts |
| 5 | [`wsl-vista.md`](wsl-vista.md) | Ubuntu, VistA (about 9 GB), the toolkit, VS Code |
| 6 | [`ssh.md`](ssh.md) | Needs Tailscale (2) and Ubuntu (5) |
| 7 | [`hardening.md`](hardening.md) | Last: it changes UAC, locking and remote access, so everything else is set up and tested first; restart |

## 6. Finish

1. Make new SSH keys for this laptop (outgoing, to GitHub and minty); add them there and revoke the old laptop's keys. Never copy private keys from the old machine (decision 0002).
2. Final check, in an admin window: every line should be `[ok]`.

   ```powershell
   .\scripts\Invoke-Rebuild.ps1 -Step All
   ```

3. Put the health commands on your Path (`health.md`, "Set up"), open a new admin window and run `pc-health`. On different hardware `pc-exposure` reports that machine's own services and startup entries: bring `config/health/settings.json` up to date.
4. From minty: `ssh dell-win11 whoami` and `ssh -p 2222 dell-win11 whoami`, then `ssh dell-win11 ll .` (the profile and the terminal tools answer over SSH: `ssh.md`, section 5); from the phone or Mac, RustDesk to the laptop's Tailscale address.

## If something goes wrong

- **A rebuild step fails or is interrupted:** read its message, fix the cause, run the same step again.
- **Setup fails or Windows won't start:** boot the USB drive again (F12) and start over from section 2. Nothing of value is on the laptop, so a second install costs only time.
