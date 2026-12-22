# SSH: into the laptop, and out from it

Incoming (sections 1 to 3): SSH from the tailnet, Windows sshd on port 22 (lands in PowerShell 7, the `.msi`; decision 0019), Ubuntu sshd on port 2222. Keys only, user `rafael` only, Tailscale addresses only. Rebuild step **Ssh**.

Outgoing (section 4): the laptop's own keys, for SSH to minty and for GitHub. By hand, once per machine.

Section 5: how an SSH session differs from sitting at the laptop, and what keeps the same commands working in both.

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

## 5. An SSH session, next to sitting at the laptop

`ssh dell-win11` opens PowerShell 7 with the same profile as a window at the laptop, so the same commands answer. Measured in new sessions on 2026-12-22: the profile's names were defined (`ls`, `l`, `la`, `ll`, `lla`, `lt`, `c`, `cls`, `cla`, `cll`, `..`, `...`, `....`, `which`, `path`, `y`, `z`, `zi`, `x` and the 19 `x` commands; `apps.md`, File lists and the two sections after it); the four file lists and `lt` listed a folder; each of these answered with its version: `claude`, bat, btop, duf, dust, eza, fastfetch, fd, fzf, jq, lazygit, micro, ripgrep, tealdeer (`tldr`), Yazi, zoxide, Poppler's `pdftotext`, `git`, `gh`, `code`, `firefoxpwa`, `tailscale` and `winget`; `wsl` ran a command in Ubuntu; `pc-health` ran whole. btop, micro and Yazi drew their screens when ssh had a terminal (`ssh -t dell-win11 btop`).

What differs:

| | At the laptop | Over SSH (port 22) |
| --- | --- | --- |
| Administrator | A normal window is not; `sudo` runs one command as administrator (decision 0016) | Always: Windows gives an administrator account its full rights over SSH. `sudo` isn't needed, and every command runs as in an admin window |
| Prompt | Oh My Posh | Plain, on purpose: Oh My Posh does not run over SSH (decisions 0019, 0029) |
| `pc-health` | In a normal window the drift check is skipped | The whole check, drift included (`health.md`) |
| winget, for the per-user tools (the terminal tools, Claude Code) | Installs and upgrades them, in a normal window | winget refuses them in an administrator session (decision 0020), so not here: at the laptop, or over RustDesk. Not tried over SSH |
| A program with a window | Opens on the desktop | Nowhere to show it: an SSH session runs in Windows session 0, which has no desktop. Use RustDesk (`remote-access.md`). Not tried |
| A file list with no folder named, as one command (`ssh dell-win11 l`) | | Prints nothing, or waits: without a terminal, eza reads the names to list from its input. Name the folder (`ssh dell-win11 l .`) or give ssh a terminal (`ssh -t dell-win11 l`). `ssh dell-win11 ls` needs neither. Typed in a session they all work |

What keeps the two alike:

1. **The shell.** sshd's `DefaultShell` is PowerShell 7, the `.msi` (step Ssh checks it; decision 0019).
2. **The profile.** `config/powershell/profile.ps1`, copied to `$PROFILE` (`apps.md`, By hand, once); copy it again after it changes in the repo. Without it there is no `l`, `z` or `x`, and nothing re-makes the links (3). A single command (`ssh dell-win11 ll .`) loads it too.
3. **WinGet's links.** winget makes each per-user tool's link in a normal window, and an administrator session refuses to follow such a link. The profile re-makes them as a PowerShell 7 administrator session starts (decision 0026). So after `winget upgrade --all` at the laptop, open a new SSH session. A session that was already open, `pwsh -NoProfile` and Windows PowerShell 5.1 fail with "No application is associated with the specified file for this operation" until one has started.
4. **No Store packages for command-line tools** (decision 0019): they fail over SSH. `installerType` in `config/apps.json` holds PowerShell 7 to the `.msi`.

## Troubleshooting

| On the client you see | Cause and fix |
| --- | --- |
| Nothing; ssh hangs | The name went to an address the firewall drops. Use the Tailscale name (section 3); `getent hosts dell-win11` shows where the bare name goes; `tailscale ping dell-win11` checks the tunnel |
| `Permission denied` | sshd turned you away; the laptop's log says why: `Get-WinEvent -LogName OpenSSH/Operational -MaxEvents 10 \| Format-List TimeCreated,Message` (port 22) or `wsl -d Ubuntu-24.04 -u root -- journalctl -u ssh -n 20` (port 2222) |
| Port 2222 hangs or is refused after a restart | Ubuntu isn't running: sign in to the laptop (RustDesk), or `Start-ScheduledTask 'Start Ubuntu'` |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | New install, new host keys: the two `ssh-keygen -R` lines above |
| The step's `-Apply` fails in Ubuntu | Run it again; it finishes an install left half-done |
| `Program '...' failed to run ... No application is associated with the specified file for this operation` | winget made that tool's link in a normal window, and an SSH session won't follow it (section 5; decision 0026). Open a new SSH session: the profile re-makes the link as it starts, and the tool then works in every session |
| `l`, `z` or an `x` command "is not recognized" | The profile isn't installed, or the shell isn't PowerShell 7: `$PSVersionTable.PSVersion` and `Test-Path $PROFILE`; copy the profile again (`apps.md`, By hand, once) |
| `ssh dell-win11 l` prints nothing, or never returns | No folder named and no terminal (section 5): `ssh dell-win11 l .` |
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

## Lessons (2026-12-22)

1. `ll`, `la` and `claude` failed in SSH sessions and worked at the laptop: an SSH session is an administrator session, and Windows (26H2) won't follow there a link that winget made in a normal window (`apps.md`, Lessons; decision 0026). Anything an administrator session distrusts fails over SSH first.
2. Section 5 was written from new sessions after the repair, with each tool run once. `ssh dell-win11 pc-health` ran the drift check with nothing skipped (4 minutes 23 seconds); `health.md` had said it was skipped.
3. `ssh dell-win11 l` printed nothing, and with its input left open it waited until it was stopped: eza, given no folder and no terminal, reads names from its input. The same line with a folder named, or with `ssh -t`, listed the folder.
4. Oh My Posh does not run in an SSH session, and that is now a decision of its own (0029), not a stopgap. The reasons: it breaks things (a Store package; lesson 3 of 2026-12-15 is what one did to the desktop), it runs before every prompt, and over SSH it adds only looks and the git branch. A plain prompt in an SSH session is right, not a fault: do not "repair" it.
