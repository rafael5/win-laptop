# SSH into the laptop

SSH from the tailnet: Windows sshd on port 22 (lands in Windows PowerShell 5.1), Ubuntu sshd on port 2222. Keys only, user `rafael` only, Tailscale addresses only. Rebuild step **Ssh**.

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

## Troubleshooting

| On the client you see | Cause and fix |
| --- | --- |
| Nothing; ssh hangs | The name went to an address the firewall drops. Use the Tailscale name (section 3); `getent hosts dell-win11` shows where the bare name goes; `tailscale ping dell-win11` checks the tunnel |
| `Permission denied` | sshd turned you away; the laptop's log says why: `Get-WinEvent -LogName OpenSSH/Operational -MaxEvents 10 \| Format-List TimeCreated,Message` (port 22) or `wsl -d Ubuntu-24.04 -u root -- journalctl -u ssh -n 20` (port 2222) |
| Port 2222 hangs or is refused after a restart | Ubuntu isn't running: sign in to the laptop (RustDesk), or `Start-ScheduledTask 'Start Ubuntu'` |
| `REMOTE HOST IDENTIFICATION HAS CHANGED` | New install, new host keys: the two `ssh-keygen -R` lines above |
| The step's `-Apply` fails in Ubuntu | Run it again; it finishes an install left half-done |

**Testing from the laptop itself:** port 2222 doesn't answer on the laptop's own Tailscale address (mirrored networking), though it does from other machines; test 2222 from minty, or locally with `Test-NetConnection 127.0.0.1 -Port 2222`.

## Lessons (2026-12-13)

1. Installing `openssh-server` in Ubuntu started sshd on port 22, which Windows sshd held (mirrored networking shares the ports). Now port 2222 is written first and the package's own start is held back.
2. Windows sshd ignores `AllowUsers rafael@100.64.0.0/10`; both configs say `AllowUsers rafael`, and the address limit is in the firewall only, IPv4 and IPv6.
3. On minty the bare name `dell-win11` resolved to the laptop's home Wi-Fi address, which the firewall drops, so ssh hung; the Tailscale name works.
4. Ubuntu's sshd answers only while Ubuntu runs: the task `Start Ubuntu` (`wsl-vista.md`).
