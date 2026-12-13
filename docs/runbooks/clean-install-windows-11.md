# Clean install of Windows 11 Pro, then rebuild from the repo

Decision 0005. Wipes the laptop completely; nothing is carried over. After step 4 everything is done by the rebuild steps in `scripts/` (rebuild module spec), except a few by-hand steps listed here.

Written from the first run on 2026-12-12 and 13 (Dell Latitude 5320, Windows 11 Pro 26H2, build 26300), in the order that avoids the mistakes made then. **Watch out** notes mark each one. What happened on that run, and its progress, are in [`install-log-2026-12.md`](install-log-2026-12.md).

Read this on GitHub from your phone or minty while the laptop is being wiped (github.com/rafael5/win-laptop, signed in: the repo is private).

## 1. Before the install

1. **USB installer:** Microsoft's Media Creation Tool, Windows 11, on a stick of 8 GB or more. If the tool fails with 0x80070057-0xA001B, wipe the stick (`Clear-Disk`, one FAT32 MBR partition) and run it again.
2. **Answer file:** copy `config/install/autounattend.xml` to the root of the stick. It is meant to create the local account `rafael` offline and skip the Microsoft account screens. **Watch out:** on 2026-12-12 setup ignored it; step 2.4 covers both cases.
3. **Secure Boot on:** F2 at power-on > BIOS setup > Boot Configuration > Secure Boot > Enable. Turning it on may start automatic device encryption with no recovery key saved; the wipe removes it.
4. **Have to hand:** Wi-Fi password, a Microsoft account (in case setup insists on one), sign-ins for GitHub, Tailscale and Proton Pass (on your phone or another machine), and the StartAllBack licence.
5. **minty:** nothing to prepare. Its public SSH key is already in `config/ssh/authorized_keys`. Only a new or changed key needs step 5.7.1.

## 2. Install

1. With the stick in, restart and press **F12** for the one-time boot menu; choose the USB drive.
2. Choose **Windows 11 Pro** and **"I don't have a product key"**. The licence activates from the laptop's digital licence once online.
3. Choose **Custom: install Windows only**. Delete every partition on the internal disk (Disk 0) and install to the unallocated space. This erases everything on the laptop.
4. **The device name and account.**
   - If setup asks for a device name, enter **`dell-win11`**. Tailscale and SSH from minty use this name.
   - If the answer file is read, setup signs in as `rafael` with **no password**: set one at once (Ctrl+Alt+Del > Change a password) and keep it in Proton Pass.
   - **Watch out:** if setup ignores the answer file and makes you sign in with a Microsoft account, its profile folder is named from the email (`C:\Users\rmric` last time). Don't rename that account or its folder. Instead:
     1. In that account, open an admin Windows PowerShell and create the local admin `rafael` with no password, which must be changed at first sign-in:
        ```powershell
        New-LocalUser -Name rafael -FullName Rafael -NoPassword
        Add-LocalGroupMember -Group Administrators -Member rafael
        net user rafael /logonpasswordchg:yes
        ```
     2. Sign out, sign in as `rafael`, set the password and keep it in Proton Pass.
     3. Do everything from step 3 on as `rafael`. Once `rafael` works, remove the Microsoft account and its profile: Settings > Accounts > Other users > Remove. Only `C:\Users\rafael` and `C:\Users\Public` should be left.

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
- BitLocker may switch itself on (automatic device encryption). Leave it; the hardening spec decides how it is set up and where the recovery key is kept. Never put the recovery key in this repo.
- Connect to Wi-Fi and run Windows Update (Settings) until nothing is left, restarting as asked.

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

The last two lines give Git the author identity the repo's commits use; without them `git commit` stops with "Author identity unknown".

## 5. Rebuild

### How to run a step

Open Windows Terminal **as administrator** (5.1 or 7, either works: the runner always runs steps in Windows PowerShell 5.1). **Watch out:** Windows blocks scripts by default, so in every new window, after a restart for example, first run:

```powershell
Set-Location "$HOME\git\rafael5\win-laptop"; Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass -Force; git pull
```

Each block below checks the step (nothing changes), applies it, then checks again. Read the first check before applying. Every line of the last check should be `[ok]`. If a step fails or is interrupted, read its message, fix the cause, and run its `-Apply` line again: steps only do what is still missing. Each step's script (`scripts/steps/<Step>.ps1`) explains at its top what it does and why.

### 5.1 Apps

Installs Windows Terminal, PowerShell 7, Claude Code, Git, GitHub CLI, VS Code, WSL, Tailscale, RustDesk, 7-Zip, Proton Pass, Dell Command | Update, StartAllBack and XMeters; removes the bundled extras. The check lists Ubuntu as `[other]`: step 5.5 installs it.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Apps
.\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Apps
```

Claude Code and VS Code install per user: run this step again in any other account that needs them.

### 5.2 Tailscale and RustDesk (by hand)

Signed in now, so remote help and SSH from minty work for the rest of the rebuild.

1. **Tailscale:** open it from the Start menu and sign in. In the Tailscale admin console, check the laptop appears as `dell-win11`, turn off key expiry for it, and remove the old laptop's entry if it is still there.
2. Check from the laptop: `tailscale status` lists `dell-win11` and minty (`active` once you connect to it).
3. **RustDesk:** settings as in the dev environment spec, Phase 3. Settings > Security > Unlock security settings:
   - **Enable direct IP access** (port 21118).
   - **Permanent password:** long and random, kept in Proton Pass.
   - **Use IP whitelisting:** `100.64.0.0/10` and `fd7a:115c:a1e0::/48` (Tailscale's ranges). Connections through RustDesk's public relay come from other addresses, so they are refused: only connections over Tailscale get in (decision 0010).

   Connect from any device on the tailnet (minty, the phone, the Mac) by typing the laptop's Tailscale address (`tailscale ip -4`, now 100.70.87.68) in RustDesk's ID box, with Tailscale on there. **Watch out:** connecting by RustDesk ID goes through the public relay and now fails with "your IP is blocked by the peer"; replace saved ID entries with the address. Step Harden (5.9) also limits RustDesk's firewall rules to Tailscale addresses.

### 5.3 Firmware

BIOS and driver updates from Dell. Restart afterwards if it says so.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Firmware
.\scripts\Invoke-Rebuild.ps1 -Step Firmware -Apply
Restart-Computer
```

### 5.4 Desktop

Desktop settings (desktop module spec): mouse-over window activation, classic right-click menu, light mode, no ads or suggestions. Per user, so run it in your own account. Sign out and back in afterwards.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Desktop
.\scripts\Invoke-Rebuild.ps1 -Step Desktop -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Desktop
```

### 5.5 Wsl

Copies `.wslconfig`, installs Ubuntu 24.04, writes `/etc/wsl.conf`, adds the task `Start Ubuntu` (starts Ubuntu with no window at each sign-in), then runs the vista-forge VistA setup inside Ubuntu (about 9 GB download).

- Ubuntu's first start asks for a Linux user name and password: use **`rafael`**, and keep the password in Proton Pass. At the Ubuntu prompt type `exit` to let the step go on. The VistA setup's `sudo` asks for that password.
- If Windows asks for a restart after installing WSL, restart and run the `-Apply` line again.
- **Watch out:** the VistA setup may stop while VistA starts (exit code 137: it ran out of memory). Run the `-Apply` line again; it carries on.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Wsl
.\scripts\Invoke-Rebuild.ps1 -Step Wsl -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Wsl
```

### 5.6 VistaForge

The vista-forge toolkit on Windows (`m`, `v`) and its VS Code extensions. No admin needed; open a new window afterwards for the Path change.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step VistaForge
.\scripts\Invoke-Rebuild.ps1 -Step VistaForge -Apply
```

### 5.7 Ssh

SSH from minty into this laptop over Tailscale: Windows on port 22 (lands in Windows PowerShell 5.1), Ubuntu on port 2222. Keys only, user `rafael` only, Tailscale addresses only. Needs Tailscale signed in (5.2) and Ubuntu set up (5.5). The design and the reasons behind it are in the dev environment spec, Phase 4, "OpenSSH server (as built)".

**5.7.1 Keys (only for a new or changed key).** `config/ssh/authorized_keys` holds one public key per line for each machine allowed in; minty's is there already (fingerprint `SHA256:gdA17Us5...`). To add a key, send it from that machine with Taildrop. **Watch out:** the laptop can't fetch it over SSH, because Tailscale SSH is not on for minty; and minty is reached through RustDesk, which can't paste into it, so keep commands typed on minty short. On minty:

```bash
sudo tailscale file cp ~/.ssh/id_ed25519.pub dell-win11:
```

Windows saves it to Downloads without asking. On the laptop, add it with the machine's name as its comment, check that the fingerprint matches `ssh-keygen -lf ~/.ssh/id_ed25519.pub` on minty, and commit:

```powershell
$k = (Get-Content -Raw "$HOME\Downloads\id_ed25519.pub").Trim() -replace '\S+$', 'minty'
Add-Content -Encoding ascii config\ssh\authorized_keys $k
ssh-keygen -lf config\ssh\authorized_keys
git add config\ssh\authorized_keys; git commit -m "SSH: allow minty's key"; git push
```

**5.7.2 Run the step.** The first time takes a few minutes (Windows downloads the OpenSSH server).

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Ssh
.\scripts\Invoke-Rebuild.ps1 -Step Ssh -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Ssh
```

**5.7.3 On minty, once.** **Watch out:** use the laptop's Tailscale name. The bare name `dell-win11` resolved on minty to the laptop's home Wi-Fi address, which the firewall drops without answering, so ssh just hung. Add this to `~/.ssh/config` on minty:

```text
Host dell-win11
  HostName dell-win11.warg-torino.ts.net
  User rafael
```

Then test:

```bash
ssh dell-win11 whoami
ssh -p 2222 dell-win11 whoami
```

The first prints `dell-win11\rafael`, the second `rafael`. Each asks once to confirm the host key: type `yes` only if the fingerprint matches what the laptop shows (they are new with every install):

```powershell
ssh-keygen -lf C:\ProgramData\ssh\ssh_host_ed25519_key.pub
wsl -d Ubuntu-24.04 -- ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

**Watch out:** after a reinstall, minty refuses with "REMOTE HOST IDENTIFICATION HAS CHANGED". Forget the old host keys on minty, then connect again:

```bash
ssh-keygen -R dell-win11.warg-torino.ts.net
ssh-keygen -R '[dell-win11.warg-torino.ts.net]:2222'
```

**If it doesn't connect:**

| On minty you see | Cause and fix |
| --- | --- |
| Nothing; ssh hangs | The name went to an address the firewall drops. Use the Tailscale name (5.7.3); `getent hosts dell-win11` shows where the bare name goes; `tailscale ping dell-win11` checks the tunnel. |
| `Permission denied` | sshd turned you away; the laptop's log says why: `Get-WinEvent -LogName OpenSSH/Operational -MaxEvents 10 \| Format-List TimeCreated,Message` (port 22) or `wsl -d Ubuntu-24.04 -u root -- journalctl -u ssh -n 20` (port 2222). |
| Port 2222 hangs or is refused after a restart | Ubuntu isn't running: sign in to the laptop, or run `Start-ScheduledTask 'Start Ubuntu'`. |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | New install, new host keys: the two `ssh-keygen -R` lines above. |
| The step's `-Apply` fails in Ubuntu | Run it again; it finishes an install left half-done. |

### 5.8 By hand, once

1. **No widgets:** `gpedit.msc` > Computer Configuration > Administrative Templates > Windows Components > Widgets > **Allow widgets** > **Disabled**. **Watch out:** a script can't set this (Windows refused the write, even as administrator), so it is done here.
2. **StartAllBack:** enter the licence (from Proton Pass); Windows 10 Start menu and taskbar; taskbar at the top, small icons.
3. **XMeters:** right-click the taskbar > Toolbars > XMeters (after StartAllBack).
4. **Folder toolbars:** right-click the taskbar > Toolbars > New toolbar, once for each folder below. The third needs Ubuntu running (it is, after 5.5).
   ```text
   C:\Users\rafael
   C:\Users\rafael\Desktop
   \\wsl.localhost\Ubuntu-24.04\home\rafael
   ```
5. **Windows Terminal:** Settings > Startup > Default profile > PowerShell > Save.
6. **VS Code:** Accounts (bottom left) > Backup and Sync Settings; sign in. Then run **WSL: Connect to WSL** and install the toolkit's extensions in that window too (toolkit's WINDOWS-VISTA-DEV.md, "Your editor").
7. **Active hours:** Settings > Windows Update > Advanced options > Active hours > Manually, 07:00 to 01:00 (the 18-hour maximum). Update restarts then happen only between 01:00 and 07:00; afterwards sign in through RustDesk to start Ubuntu (decision 0010).

### 5.9 Harden (last)

Hardening, week 1 (hardening spec): UAC asks for a password, telemetry and AI features off, firewall logging, attack surface reduction rules (blocking, except the ransomware rule, still in audit) and potentially unwanted apps blocked, PowerShell logging, 33 unneeded services disabled (decision 0009), and RustDesk's firewall rules limited to Tailscale addresses (decision 0010). Last, because it changes UAC, locking and remote access: everything else is set up and tested first. The first line saves the check to the Desktop; its `[change]` lines are the old values, the only record for undoing a setting.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Harden > "$HOME\Desktop\harden-before.txt"
.\scripts\Invoke-Rebuild.ps1 -Step Harden -Apply
Restart-Computer
```

After the restart, in a new admin window (the `Set-Location` line first):

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Harden
```

Then check WSL, VS Code, Tailscale and Git still work, and from minty `ssh dell-win11 whoami` and `ssh -p 2222 dell-win11 whoami`. What else is done for hardening, and what is left out on purpose, is in decision 0010 (an always-on laptop at home, used remotely).

**Watch out:** printing is off (Print Spooler disabled, so Print to PDF too), and the laptop no longer shows up in other PCs' Network folder. Both are on purpose. To turn a service back on, follow decision 0009 (take its entry out of the settings file, set `Start` back to the value in `harden-before.txt`, restart).

## 6. Afterwards

1. Make new SSH keys for this laptop (outgoing, to GitHub and minty); add them there and revoke the old laptop's keys.
2. Final check, in an admin window: every line should be `[ok]`.

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step All
```

## If something goes wrong

- **A rebuild step fails or is interrupted:** read its message, fix the cause, run the same step again.
- **Setup fails or Windows won't start:** boot the USB drive again (F12) and start over from step 2. Nothing of value is on the laptop, so a second install costs only time.
