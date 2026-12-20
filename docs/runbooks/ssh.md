# SSH: into the laptop, and out from it

Incoming (sections 1 to 3): SSH from the tailnet, Windows sshd on port 22 (lands in PowerShell 7, the `.msi`; decision 0019), Ubuntu sshd on port 2222. Keys only, user `rafael` only, Tailscale addresses only. Rebuild step **Ssh**.

Outgoing (section 4): the laptop's own keys, for SSH to minty and for GitHub. By hand, once per machine.

| | |
| --- | --- |
| Config | `config/ssh/sshd_config` (Windows), `config/ssh/sshd-wsl.conf` (Ubuntu), `config/ssh/authorized_keys` (one public key per machine allowed in) |
| Admin | yes |
| Needs | Tailscale signed in (`remote-access.md`); Ubuntu set up (`wsl-vista.md`) |
| Spec | rebuild module spec; dev environment spec, Phase 4, "OpenSSH server (as built)" (design and reasons) |

## 1. Keys (only for a new or changed key)

`config/ssh/authorized_keys` holds minty's key already (fingerprint `SHA256:gdA17Us5...`). To add a machine's key, send it with Taildrop. On that machine (minty here):

```bash
sudo tailscale file cp ~/.ssh/id_ed25519.pub dell-win11:
```

Windows saves it to Downloads without asking. On the laptop, add it with the machine's name as its comment, check the fingerprint matches `ssh-keygen -lf ~/.ssh/id_ed25519.pub` on the sending machine, and commit:

```powershell
$k = (Get-Content -Raw "$HOME\Downloads\id_ed25519.pub").Trim() -replace '\S+$', 'minty'
Add-Content -Encoding ascii config\ssh\authorized_keys $k
ssh-keygen -lf config\ssh\authorized_keys
git add config\ssh\authorized_keys; git commit -m "SSH: allow minty's key"; git push
```

Then run the step (section 2) to copy the list to Windows and Ubuntu. To revoke a key, delete its line and do the same.

**Watch out:** the laptop can't fetch a key from minty over SSH (Tailscale SSH is off for minty), and minty is reached through RustDesk, which can't paste into it: keep commands typed on minty short.

## 2. Run the step

The first time takes a few minutes (Windows downloads the OpenSSH server).

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Ssh
.\scripts\Invoke-Rebuild.ps1 -Step Ssh -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Ssh
```

**Watch out:** in a window that is not admin, the check shows `[change] administrators_authorized_keys` only because it can't read that protected file. Check in an admin window.

## 3. On each client, once (minty)

Use the laptop's Tailscale name. Add to `~/.ssh/config`:

```text
Host dell-win11
  HostName dell-win11.warg-torino.ts.net
  User rafael
```

Test:

```bash
ssh dell-win11 whoami            # dell-win11\rafael   (Windows: the same rafael, with the computer name in front)
ssh -p 2222 dell-win11 whoami    # rafael              (Ubuntu)
```

Each asks once to confirm the host key: type `yes` only if the fingerprint matches what the laptop shows (they are new with every install):

```powershell
ssh-keygen -lf C:\ProgramData\ssh\ssh_host_ed25519_key.pub
wsl -d Ubuntu-24.04 -- ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

After a reinstall, the client refuses with "REMOTE HOST IDENTIFICATION HAS CHANGED". Forget the old host keys there, then connect again:

```bash
ssh-keygen -R dell-win11.warg-torino.ts.net
ssh-keygen -R '[dell-win11.warg-torino.ts.net]:2222'
```

## 4. Outgoing: this laptop's own keys (new machine, or to replace them)

One key in Windows (to minty) and one in Ubuntu (to minty and GitHub); no passphrase, so Claude Code and scripts can use them unattended (decision 0010: theft is not the concern). Windows git uses HTTPS (Git Credential Manager), so the Windows key doesn't go on GitHub. Never copy private keys from an old machine, and never put one in this repo (decision 0002, CLAUDE.md rule 5).

| Key | Comment | Fingerprint (2026-12-13) | Allowed on |
| --- | --- | --- | --- |
| Windows `~\.ssh\id_ed25519` | `dell-win11` | `SHA256:4LclRjGV...` | minty |
| Ubuntu `~/.ssh/id_ed25519` | `dell-win11-wsl` | `SHA256:rwnPeu/n...` | minty, GitHub |

**4.1 Make the keys** (Git Bash or PowerShell 7; in Windows PowerShell 5.1 the empty `-N` passphrase gets lost):

```bash
ssh-keygen -q -t ed25519 -N "" -C dell-win11 -f ~/.ssh/id_ed25519
wsl -d Ubuntu-24.04 -- ssh-keygen -q -t ed25519 -N '' -C dell-win11-wsl -f /home/rafael/.ssh/id_ed25519
```

**4.2 Send the public keys to minty** by Taildrop, under clear names (on the laptop):

```powershell
Copy-Item $HOME\.ssh\id_ed25519.pub $env:TEMP\dell-win11.pub
wsl -d Ubuntu-24.04 -- cat /home/rafael/.ssh/id_ed25519.pub | Set-Content -Encoding ascii $env:TEMP\dell-win11-wsl.pub
tailscale file cp $env:TEMP\dell-win11.pub $env:TEMP\dell-win11-wsl.pub minty:
```

On minty (typed through RustDesk, so short):

```bash
sudo tailscale file get ~
cat ~/dell-win11*.pub >> ~/.ssh/authorized_keys
sudo rm ~/dell-win11*.pub
nano ~/.ssh/authorized_keys
```

In nano, delete the old laptop's lines and give every line a comment naming its machine. To tell keys apart, compare `ssh-keygen -lf ~/.ssh/authorized_keys` with each machine's `ssh-keygen -lf ~/.ssh/id_ed25519.pub`: comments mislead (on 2026-12-13 minty's own key said `your_email@example.com`, GitHub's example; the Mac's said `minty`; the old Windows 10 laptop's said the account's email). minty's list on 2026-12-13: minty's own key (`SHA256:gdA17Us5...`), `rmr-mac` (`SHA256:M+q27lSO...`), `dell-win11`, `dell-win11-wsl`.

**4.3 GitHub:** github.com > Settings > SSH and GPG keys > New SSH key, title `dell-win11-wsl`, paste Ubuntu's public key. Delete the old laptop's key (match fingerprints, as above). Keep minty's.

**4.4 Client config.** In Windows (`~\.ssh\config`) and in Ubuntu (`~/.ssh/config`, mode 600):

```text
Host minty
  HostName minty.warg-torino.ts.net
  User rafael
```

**4.5 Host keys and test.** The first connection asks to trust the host key. minty's is `SHA256:wG3g+ECx2nynillQUTxRoZE0z/UR1s4Cfqbd7Mky6gE` (check on minty: `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`); GitHub's ed25519 key is `SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU` (published by GitHub). Then:

```powershell
ssh minty hostname                                  # mini-mint
wsl -d Ubuntu-24.04 -- ssh minty hostname           # mini-mint
wsl -d Ubuntu-24.04 -- ssh -T git@github.com        # Hi rafael5! You've successfully authenticated...
```

## Troubleshooting

| On the client you see | Cause and fix |
| --- | --- |
| Nothing; ssh hangs | The name went to an address the firewall drops. Use the Tailscale name (section 3); `getent hosts dell-win11` shows where the bare name goes; `tailscale ping dell-win11` checks the tunnel |
| `Permission denied` | sshd turned you away; the laptop's log says why: `Get-WinEvent -LogName OpenSSH/Operational -MaxEvents 10 \| Format-List TimeCreated,Message` (port 22) or `wsl -d Ubuntu-24.04 -u root -- journalctl -u ssh -n 20` (port 2222) |
| Port 2222 hangs or is refused after a restart | Ubuntu isn't running: sign in to the laptop (RustDesk), or `Start-ScheduledTask 'Start Ubuntu'` |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | New install, new host keys: the two `ssh-keygen -R` lines above |
| The step's `-Apply` fails in Ubuntu | Run it again; it finishes an install left half-done |
| From the laptop: `git@github.com: Permission denied (publickey)` | Ubuntu's key isn't on GitHub yet (4.3) |
| From the laptop: `Host key verification failed` | The host isn't in `known_hosts` yet, and a non-interactive ssh can't ask: connect once interactively, after checking the fingerprint (4.5) |

**Testing from the laptop itself:** port 2222 doesn't answer on the laptop's own Tailscale address (mirrored networking), though it does from other machines; test 2222 from minty, or locally with `Test-NetConnection 127.0.0.1 -Port 2222`.

## Lessons (2026-12-13)

1. Installing `openssh-server` in Ubuntu started sshd on port 22, which Windows sshd held (mirrored networking shares the ports). Now port 2222 is written first and the package's own start is held back.
2. Windows sshd ignores `AllowUsers rafael@100.64.0.0/10`; both configs say `AllowUsers rafael`, and the address limit is in the firewall only, IPv4 and IPv6.
3. On minty the bare name `dell-win11` resolved to the laptop's home Wi-Fi address, which the firewall drops, so ssh hung; the Tailscale name works.
4. Ubuntu's sshd answers only while Ubuntu runs: the task `Start Ubuntu` (`wsl-vista.md`).
5. Outgoing keys: key comments were misleading (an email address, GitHub's example address); fingerprints told which machine each key belonged to. Commands sent into `wsl.exe` from Git Bash need `MSYS_NO_PATHCONV=1` (it rewrites `/home/...` paths), and quoting is safest with the script on standard input.

## Lessons (2026-12-15)

1. Tried PowerShell 7 as the SSH shell: `DefaultShell` set by hand to the Store package's `C:\Users\rafael\AppData\Local\Microsoft\WindowsApps\pwsh.exe`. sshd then refused every login ("User rafael not allowed because shell ... does not exist", shown on minty as `Permission denied (publickey)`); only a session opened before the change still worked, and the value was set back to Windows PowerShell 5.1 from it. The stored value had stray single quotes, so a clean value was not tried; most likely sshd can't see the Store app's execution alias, which is not a real file. PowerShell 7.7 ships only as MSIX and zip (no `.msi`), so there is no Program Files install to point at. For PowerShell 7 over SSH, run `pwsh` in the session, or from minty `ssh -t dell-win11 pwsh -NoLogo`.
2. Before changing anything that sshd reads, keep an SSH session open and test from a second one: a broken change refuses new logins only.
3. `pwsh` left running in an SSH session blocks PowerShell 7 on the desktop. An SSH session from minty (Windows PowerShell 5.1, with `pwsh` started in it three levels deep) stayed open; afterwards every desktop `pwsh`, and the Terminal's PowerShell tab, failed with `Program 'pwsh.exe' failed to run: Access is denied`. The AppModel-Runtime/Admin log showed `0x80070005: Cannot add process ... to Desktop AppX container` for `Microsoft.PowerShell_7.7.1.0`: the Store package runs in one container per user, and the desktop can't join one created in the SSH session (session 0, admin token). Find them with `Get-CimInstance Win32_Process -Filter "Name='pwsh.exe'" | Select ProcessId,ParentProcessId,SessionId` (session 0 is SSH). Stopping them needs admin: `sudo taskkill /F /T /PID <the SSH shell's pid>`. After that, `pwsh` and the Oh My Posh prompt worked. Exit `pwsh` and the SSH session when done.

## Lessons (2026-12-20)

1. Lesson 1 of 2026-12-15 is out of date: winget does have an `.msi` of PowerShell 7 (`--installer-type wix`; 7.6.11 when the Store had 7.7.1). With it installed in `C:\Program Files\PowerShell\7`, `DefaultShell` was set to its `pwsh.exe` and sshd restarted, by hand and outside this runbook (recorded here afterwards); new SSH sessions opened in PowerShell 7. Step Ssh now sets it (decision 0019). The Store-container lockout of lesson 3 can't happen with the `.msi`.
2. Oh My Posh is still a Store package, so the profile doesn't start it in SSH sessions (`SSH_CONNECTION` set), to avoid lesson 3's lockout for the prompt.
