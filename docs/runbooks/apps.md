# Apps

The apps on the laptop, and the bundled Store apps taken off it. Rebuild step **Apps**.

| | |
| --- | --- |
| Config | `config/apps.json` (to install), `config/appx-remove.json` (to remove) |
| Admin | yes, then once more in a normal window for the per-user terminal tools (decision 0020) |
| Needs | the repo cloned (`new-machine.md`, section 4) |
| Spec | rebuild module spec |

Installs Windows Terminal, PowerShell 7, Claude Code, Firefox and PWAsForFirefox (`firefoxpwa`), Citrix Workspace, Git, GitHub CLI, VS Code, WSL, Tailscale, RustDesk, 7-Zip, Proton Pass, Dell Command | Update, StartAllBack, XMeters and Yazi, the terminal tools (bat, btop, duf, dust, eza, fastfetch, fd, fzf, jq, lazygit, micro, Oh My Posh, Poppler, ripgrep, tealdeer, zoxide) and the JetBrainsMono Nerd Font, and removes the bundled extras for all users and from the Windows image. RustDesk isn't in winget: the step installs the latest `.msi` from its GitHub releases.

## Run

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Apps
.\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Apps
```

`-Apply` in an admin window installs everything except the portable, per-user tools, and names them in a warning. Run `-Apply` once more in a normal (not admin) window for those; it leaves RustDesk and the Store-app removals alone. From a normal window, `sudo powershell -NoProfile -ExecutionPolicy Bypass -File .\scripts\Invoke-Rebuild.ps1 -Step Apps -Apply` does the admin run without opening a second window (`hardening.md`, sudo).

The check lists Ubuntu as `[other]`: `wsl-vista.md` installs it.

## By hand, once

- **GitHub CLI:** `gh auth login`, then `gh auth setup-git` (lets git push to GitHub).
- **Firefox as the default browser:** Settings, Apps, Default apps, Firefox, **Set default** (or `start ms-settings:defaultapps`). Windows protects this choice from scripts, so it stays a by-hand step; do it again in each account. Edge stays installed but is never the default (hardening spec).
- **PWAsForFirefox extension:** winget installs only the native part (`filips.FirefoxPWA`, the `firefoxpwa` command). The extension comes with Firefox Sync: sign in to Firefox and it is added with the others. Then follow its set-up page (it finds the native part and installs its Firefox runtime). `firefoxpwa --version` shows the installed version.
- **PSFzf and Terminal-Icons modules** (fzf's keys in PowerShell; icons in `Get-ChildItem`; not winget packages): in PowerShell 7, `Install-Module PSFzf, Terminal-Icons -Scope CurrentUser`.
- **Pester** (runs the repo's tests in `tests/`; Windows' own Pester 3.4 is too old for them): in PowerShell 7, `Install-Module Pester -MinimumVersion 5.5.0 -Scope CurrentUser -Force -SkipPublisherCheck`. Then, in the repo folder, `Invoke-Pester tests`: every line `[+]`, "Failed: 0". Run it after changing a script or a config file (decision 0014: by hand, no CI).
- **PowerShell profile:** in PowerShell 7, `New-Item -ItemType Directory -Force (Split-Path $PROFILE); Copy-Item config\powershell\profile.ps1 $PROFILE`, then open a new window. It adds the Oh My Posh prompt (folder, git branch and status, time of the last command; at the laptop only, never in an SSH session: decision 0029), icons in `Get-ChildItem` (Terminal-Icons), `ls`, `l`, `la`, `ll`, `lla`, `lt`, `c`, `cls`, `cla` and `cll` (file lists through eza, named as on Linux: File lists, below; `clear` itself is unchanged, and so is `ls` in scripts and pipes: decision 0031), `..`, `...`, `....`, `which` and `path` (Moving around, below), `y` (opens Yazi; `q` leaves the shell in the folder it was in, `Q` in the one you started from), `z` and `zi` (zoxide), Ctrl+T and Ctrl+R (fzf), Tab as a menu, and the `x` commands below. First of all it re-makes any WinGet link the session cannot start (decision 0026; Watch out). Windows PowerShell 5.1 is left without it: its execution policy (Restricted, the Windows default) blocks profiles. PowerShell 7 has its own policy, RemoteSigned (the `.msi`'s default), which lets the profile and local scripts run.
- **tldr pages** (for `xhelp`), once the profile is in place: `tldr --update`.
- **Terminal font:** `desktop.md`, step 5.
- **Yazi settings** (PowerShell 7, then open a new window):
  - `[Environment]::SetEnvironmentVariable('YAZI_FILE_ONE', 'C:\Program Files\Git\usr\bin\file.exe', 'User')`: Yazi tells file types apart with Git's `file.exe`.
  - `[Environment]::SetEnvironmentVariable('EDITOR', 'micro', 'User')`: the editor terminal tools open.
  - `%APPDATA%\yazi\config\yazi.toml`, so Enter on a text file offers micro, then VS Code:
    ```toml
    [opener]
    edit = [
      { run = 'micro %s', block = true,  desc = "micro",   for = "windows" },
      { run = 'code %s',  orphan = true, desc = "VS Code", for = "windows" },
    ]
    ```
- **Yazi colour theme:** in PowerShell 7, `ya pkg add yazi-rs/flavors:catppuccin-mocha` and `ya pkg add yazi-rs/flavors:catppuccin-latte`, then write `%APPDATA%\yazi\config\theme.toml` with `[flavor]`, `dark = "catppuccin-mocha"`, `light = "catppuccin-latte"`. `ya pkg upgrade` updates them.
- **VA desktop (Citrix Workspace with the PIV card):** the card reader (Identiv SCR3500 C) and the PIV card (IDEMIA) need no software of their own: Windows' CCID driver and PIV minidriver handle them (`certutil -scinfo` shows the card "available for use"). Sign in at VA's Citrix gateway in a browser (address from VA's remote-access instructions; record it here once used), choose the PIV certificate, enter the PIN, then open the desktop: Citrix Workspace opens it and passes the card into the session (worked on 2026-12-21). Edge works with no setup; Firefox uses Windows' certificates while `security.osclientcerts.autoload` is true (its default) in `about:config`. Only if the browser or Citrix rejects the certificate chain: install the Federal Common Policy CA G2 root and VA's intermediate certificates from VA's PIV instructions, and record that here. After the install, run `pc-exposure` and add Citrix's services, tasks and sign-in entries to `config/health/settings.json` (`health.md`).
- **Citrix Workspace: remove the Zoom and Teams VDI plugins** (not used: Teams runs as the web app in Edge inside the VA desktop; the installer adds both unasked; decision 0024). In a normal window, with the product codes of 2026-12-21 (`winget list --name VDI` shows the current ones):
  ```powershell
  sudo powershell -NoProfile -Command "Start-Process msiexec -ArgumentList '/x {8B999C3F-8A04-43D6-889B-3C9D281887E4} /qn' -Wait; Start-Process msiexec -ArgumentList '/x {986E7997-F252-4ADF-B165-BEDF80604CA2} /qn' -Wait"
  ```
  Then, in the same window without sudo, the two Teams packages the plugin brought (per user, Store-style): `Get-AppxPackage Microsoft.Teams.SlimCoreVdi* | Remove-AppxPackage`. Then `winget list --name VDI` lists nothing, and `pc-exposure` is all `[ok]`. Citrix's telemetry, updater and App Protection are turned off by step Harden (`hardening.md`).
- Sign-ins for Tailscale, RustDesk, StartAllBack and VS Code belong to their runbooks (`remote-access.md`, `desktop.md`, `wsl-vista.md`).

## The two PowerShells

| | Windows PowerShell 5.1 | PowerShell 7 |
| --- | --- | --- |
| Program | `powershell.exe`, part of Windows | `C:\Program Files\PowerShell\7\pwsh.exe` (the `.msi`, pinned) |
| Used for | the rebuild steps and the `pc-*` commands (the runner and the `.cmd` files start it) | everyday work: Windows Terminal's default profile, and the SSH shell |
| Execution policy | Restricted: no profile, and scripts need `-ExecutionPolicy Bypass` for that run | RemoteSigned |
| Profile | none, on purpose | `config/powershell/profile.ps1`, copied to `$PROFILE` |
| Added modules | Pester 6.3.0 (`Documents\WindowsPowerShell\Modules`, found 2026-12-21; Pester 3.4 comes with Windows) | PSFzf, Terminal-Icons, Pester 6 (`Documents\PowerShell\Modules`) |
| PSReadLine | 2.0.0 (built in) | 2.4.5 (built in) |
| Prompt | plain | Oh My Posh, default theme; plain over SSH, on purpose (decision 0029) |

Windows Terminal: default profile PowerShell (7), font JetBrainsMono NF for every profile, otherwise as installed (`desktop.md`, step 5).

## Also installed, not in `config/apps.json`

Nothing here is installed by step Apps, and a rebuild gets each one from what brings it:

- **Part of Windows:** Microsoft Edge (kept, never the default browser), OneDrive (kept, sync blocked by hardening), App Installer (winget), the Store and the bundled apps not in `config/appx-remove.json`.
- **Brought by other apps:** .NET Desktop Runtime 10, Visual C++ runtimes (also a winget dependency of `filips.FirefoxPWA`), Windows App Runtime, UI.Xaml; Mozilla Maintenance Service (Firefox).
- **Dell and Intel drivers and services** (Dell Command | Update, `updates.md`): Dell Core Services, Dell Active Pen Service, SupportAssist OS Recovery plugin, Intel Serial IO, Intel Graphics Software, Thunderbolt Control Center.
- **vista-forge toolkit** (`wsl-vista.md`, step VistaForge): on the user Path.
- **Brought by Citrix Workspace** (decision 0024): Authentication Manager, SSON, USB and DV (device redirection), Desktop Lock, Web Helper, Browser Content Redirection, the Device Posture client with deviceTRUST. Its Zoom and Teams VDI plugins are removed by hand (above).

## File lists: l, la, ll, lla, lt

File lists drawn by eza, under the names they have on Linux (decisions 0018, 0027, 0028, 0030). The Linux server draws its lists with eza too, with the same options (`aliases/base-aliases` in the `zmint` repo). They are functions in `config/powershell/profile.ps1`, so PowerShell 7 only, at the laptop and over SSH. `ls` typed at the prompt is the same list and takes Linux options (`ls -la`); in a script, a pipe or an assignment, or with an option of `Get-ChildItem` (`ls -Force`), it is `Get-ChildItem` (decision 0031).

| Command | On Linux | Shows | Runs |
| --- | --- | --- | --- |
| `l` | `ls` | short list | `eza --icons --group-directories-first` |
| `la` | `ls -a` | short list, with dot files | the same with `-a` |
| `ll` | `ls -l` | long list: attributes, size, date, git status | the same as `l` with `-l --git` |
| `lla` | `ls -la` | long list, with dot files | the same as `ll` with `-a` |
| `lt` | `lt` | the tree, two levels deep | the same as `l` with `-T -L 2` |
| `lt 3` | `lt 3` | the tree, three levels deep (any number) | the same as `l` with `-T -L 3` |
| `c` | `c` | clear the screen | `Clear-Host` |
| `cls`, `cla`, `cll` | the same | clear the screen, then `l`, `la` or `ll`; `cls` in a script only clears (decision 0030) | |

- A folder may follow any of them (`ll docs`, `lt 2 docs`), and so may any eza option: `ll --sort=size`, `l -D` (folders only), `lt 2 -a` (the tree with dot files), `lt 2 -D` (the tree, folders only). `eza --help` lists the options; `eza` typed alone is the bare program, with none of the options above.
- `la` and `lla` show the dot files and leave out what only Windows hides: `NTUSER.DAT`, `AppData`, the old `My Documents` links (decision 0028). To see those: `ls -Force`, or `eza -a`. An `-I <pattern>` of your own replaces this filter, and in a tree only the folder named is filtered.
- The lists are text: pipe `ls` (`Get-ChildItem`), not `ll`, into other cmdlets.
- As one command over SSH, name the folder: `ssh dell-win11 ll .` (`ssh.md`, section 5).

## Moving around, and what differs from Linux

`xcheat` prints every command on one screen. These are in the profile too, the same on Linux (decision 0031):

| Command | Does |
| --- | --- |
| `..`, `...`, `....` | up one, two or three folders, then clear and list |
| `z <part of a name>`, `zi` | jump to a folder used before; pick one from a list (zoxide) |
| `which <command>` | where a program is, or what an alias or function stands for |
| `path` | the folders on the Path, one a line |
| `... \| clip` | copy what is piped in (`clip.exe`, part of Windows) |

Left as Windows has them: `rm` deletes for good (on Linux it moves to the trash; `xtrash` is safe on both), and `cp` and `mv` overwrite without asking (on Linux they ask).

## Terminal tools: the x commands

Every terminal tool has a name that says what it does, behind one prefix (decision 0015). The table is `$XCommands` in `config/powershell/profile.ps1`; the tools' own names still work.

| Command | Runs | Does |
| --- | --- | --- |
| `xtop` | btop | processes and workload: CPU, memory, disk, network |
| `xinfo` | fastfetch | system summary |
| `xdisk` | dust | what is using disk space in this folder |
| `xfiles` | `y` (Yazi) | file browser |
| `xedit` | micro | text editor |
| `xfind` | fd | find files by name |
| `xgrep` | ripgrep | search inside files |
| `xview` | bat | view a file with syntax highlighting |
| `xpick` | fzf | fuzzy-pick from a list piped in |
| `xfree` | duf | free space on each drive |
| `xgit` | lazygit | git screen: stage, commit, push |
| `xtrash` | `Remove-ToTrash` (profile) | delete to the Recycle Bin; `rm` deletes for good |
| `xopen` | `Start-Process` | open a file, folder or address in its default app |
| `xpaste` | `Get-Clipboard` | print the clipboard; pipe to `clip` to copy |
| `xports` | `Get-ListeningPort` (profile) | listening network ports |
| `xip` | `Get-MyAddress` (profile) | network addresses |
| `xhelp` | tldr (tealdeer) | short examples for a command (`xhelp tar`); needs its pages (By hand, once) |
| `xcheat` | `Show-CheatSheet` (profile) | cheat sheet: every command on one screen, the same text as on Linux |
| `xjson` | jq | query and format JSON |

- The same names work on the Linux server (`aliases/base-aliases` in the `zmint` repo; decision 0031): change both together.
- `x` then Space then Tab: a menu of these commands only, each with its description. `x` then Tab, with no space, also offers the few Windows programs that start with x (`xcopy.exe`). `x top` is the same as `xtop`.
- `x` then Enter: pick one from a list (fzf).
- Arguments and piped input pass through: `xgrep -n TODO scripts`, `Get-Content config\apps.json | xjson .[0]`.

## Change it

- **Add an app:** add an entry to `config/apps.json` (its winget ID: `winget search <name>`), run the check, then `-Apply`. If it listens on the network, also decide its firewall rule (`hardening.md`). If it is a command-line tool that will run over SSH, check its installer type first (`winget show --id <id>`): if winget's default is `msix`, add `"installerType"` (`wix` for an MSI, `exe`, `inno`...) and the step pins it (decision 0019).
- **Upgrade a pinned app** (PowerShell 7): `winget upgrade --id Microsoft.PowerShell --installer-type wix` in an admin window. `pc-upgrade` skips pinned apps.
- **Add a terminal tool:** add it to `config/apps.json` as above, add one line to `$XCommands` in `config/powershell/profile.ps1`, its name to the sheet in `Show-CheatSheet` (same file) and a row to the table above. Do the same on Linux (`aliases/base-aliases` in the `zmint` repo). Run `Invoke-Pester tests` (it fails when the sheet and `$XCommands` differ), then copy the profile to `$PROFILE` again (By hand, once).
- **Remove an app:** take it out of `config/apps.json` and uninstall it by hand (`winget uninstall --id <id>`); uninstalls are asked for each time (CLAUDE.md rule 3).
- **Remove another bundled app:** add its package name to `config/appx-remove.json`. A test keeps the Store, App Installer, Terminal and Calculator off that list.

## Watch out

- Claude Code and VS Code install per user: run this step again in any other account that needs them.
- PowerShell 7 must be the `.msi`, not the Store (MSIX) package, which fails over SSH (decision 0019). If `(Get-Command pwsh).Source` is under `WindowsApps`, the Store package is back: `Get-AppxPackage Microsoft.PowerShell | Remove-AppxPackage`, then run this step with `-Apply`. winget sees the Store package as PowerShell already installed, so remove it first.
- The step refuses to run in PowerShell 7 as administrator (the Store-app commands fail there with "Class not registered"); the runner uses 5.1 for you.
- winget will not install a portable, per-user package (eza, and the other single-file terminal tools) from an administrator window: exit -1978335107, "not permitted from an administrator context on packages installed within the user scope". The step warns and names them; run `-Apply` again in a normal window (decision 0020).
- Firefox is winget's `Mozilla.Firefox`, Mozilla's own installer. The Store package keeps its profile (bookmarks, history) inside the package folder, and removing the package deletes it: copy `%LOCALAPPDATA%\Packages\Mozilla.Firefox_n80bbvh6b1yt2\LocalCache\Roaming\Mozilla\Firefox` out first.
- The PWAsForFirefox runtime (its own copy of Firefox in `%APPDATA%\FirefoxPWA\runtime`) is not updated by Firefox, winget or `pc-upgrade`: `updates.md`, Apps.
- A terminal tool or `claude` that fails in an SSH session or an admin window with "No application is associated with the specified file for this operation": winget, run in a normal window, has made its link in `%LOCALAPPDATA%\Microsoft\WinGet\Links` again, and an administrator session refuses such a link. The profile re-makes it when PowerShell 7 next starts as administrator: open a new SSH session (decision 0026).
- A RustDesk update may re-add its open firewall rule: run the Harden check afterwards (`hardening.md`).
- A Citrix Workspace upgrade runs Citrix's full installer: it may turn its updater and App Protection back on (`pc-drift` shows HRD-S34 to S38 `[change]`: re-apply Harden) and reinstall the Zoom and Teams plugins (`winget list --name VDI`; remove them again, By hand, once).
- A profile file in `Documents\WindowsPowerShell` makes every Windows PowerShell 5.1 window start with a "running scripts is disabled" error. One was found there on 2026-12-15 and deleted.

## Lessons

- 2026-12-15: the terminal tools, the font, PSFzf, the profile and the Terminal font were first set up by hand from the home folder, outside the repo, and recorded here afterwards. The profile was also copied to Windows PowerShell 5.1 and reported as working there; it was not, because the test window had inherited an execution-policy bypass. Start from the repo, and test a profile in a window opened the normal way.
- 2026-12-15: an audit of winget's packages against `config/apps.json` found micro, jq and Poppler installed but not listed (Poppler since 2026-12-15 00:02, soon after Yazi); all three were added.
- 2026-12-15: Oh My Posh and Terminal-Icons added (decision 0017), the PowerShell counterparts of oh-my-zsh's prompt themes and coloured file lists. Both need the Nerd Font in the Terminal (`desktop.md`, step 5); without it the prompt shows boxes. Installed the same day through this runbook: Apps check, `-Apply`, check all `[ok]`; Terminal-Icons with `Install-Module`; profile copied to `$PROFILE` (the old copy matched the repo, so nothing was lost).
- 2026-12-20: the Yazi Catppuccin theme was installed by hand from the home folder before this runbook recorded it (By hand, once). eza and `ll`/`la`/`l` added (decision 0018); built-in aliases such as `ls` stay as they are so scripts keep working.
- 2026-12-20: `pwsh` in an SSH session failed with "Access is denied": PowerShell 7 was the Store (MSIX) package. Replaced by hand, outside this runbook, and recorded here afterwards: `Get-AppxPackage Microsoft.PowerShell | Remove-AppxPackage`, then `winget install --id Microsoft.PowerShell --source winget --installer-type wix` (7.6.11, `C:\Program Files\PowerShell\7`). A first `winget install` without `--installer-type` did nothing while the Store package was there, and after removing it installed the MSIX again. Now `installerType` in `config/apps.json` and a winget pin (decision 0019). An audit of the Store packages found also: Firefox installed from the Store, not in `config/apps.json`; `python.exe`/`python3.exe` are Store stubs (no Python installed).
- 2026-12-20: `-Apply` in an admin window pinned PowerShell 7 but could not install eza (Watch out: portable packages). Installed by hand from a normal window with `winget install --id eza-community.eza --exact --source winget --silent` (0.23.5); the check then showed all `[ok]`. The step itself is not fixed yet.
- 2026-12-20: the step fixed the same day (decision 0020): `-Apply` no longer demands an administrator window; it installs what the window allows and says what is left. Firefox added to `config/apps.json` as winget `Mozilla.Firefox`; the Store copy (162.0.1, not signed in to Sync) was removed by hand with `Get-AppxPackage Mozilla.Firefox | Remove-AppxPackage` after its profile was copied to `%APPDATA%\Mozilla\Firefox`. The `python` Store stubs are left as they are: this laptop tests code written on the Linux Mint server, and needs no Python of its own for now.
- 2026-12-20: an audit of the runbooks against the laptop found three Yazi and editor settings made by hand on 2026-12-15 and never recorded: the user variables `YAZI_FILE_ONE` and `EDITOR`, and `yazi.toml` (now under By hand, once). A leftover `yazi.toml.bak` beside it, an earlier draft that Yazi did not read, was deleted. Apps, modules, both PowerShells' profiles and policies, the Terminal settings and the winget pin all matched what is written here.
- 2026-12-20: Pester installed for PowerShell 7 (6.3.0: `-MinimumVersion 5.5.0` takes the newest). The tests, never run on this laptop before, passed 33 of 33 in PowerShell 7, and in Windows PowerShell 5.1 with the same module loaded by its path (`Import-Module $HOME\Documents\PowerShell\Modules\Pester\6.3.0\Pester.psd1`).
- 2026-12-21: PWAsForFirefox added to `config/apps.json` as winget `filips.FirefoxPWA` (an `.msi`; 2.21.0 the latest when added). Like every entry it has no version, so `-Apply` installs the latest and `pc-upgrade` keeps it current. The browser extension arrives with Firefox Sync (By hand, once).
- 2026-12-21: installed through this runbook: Apps check (`[install] Firefox PWA`), `-Apply` with inline sudo from a normal window, check again all `[ok]`. `firefoxpwa --version`: 2.21.0, in `C:\Program Files\FirefoxPWA` (added to the machine Path; open a new window to have it). From Claude Code's `!` (Git Bash), write the script path with forward slashes: `./scripts/Invoke-Rebuild.ps1`; backslashes are lost.
- 2026-12-21: Citrix Workspace added to `config/apps.json` (winget `Citrix.Workspace`, an `exe` installer, so no pin) for the VA desktop with the PIV card. Before it, the reader and card already worked with Windows' own drivers, and no hardening setting touches the smart card services (SCardSvr, ScDeviceEnum, CertPropSvc). ActivClient, named in older VA instructions, is not needed on Windows 11.
- 2026-12-21: installed through this runbook: Apps check (`[install] Citrix Workspace`), `-Apply` from a normal window (Claude Code's shell, not elevated), check again all `[ok]`; Citrix Workspace 27.1.0.183. It added 5 sign-in entries, 3 services and Zoom's VDI plugin management (a service and a task), all now in `pc-exposure`'s expected lists. Signing in to the VA desktop is still to do (By hand, once).
- 2026-12-21: VA desktop sign-in with the PIV card worked. What Citrix Workspace installed, and what each part is for: the app itself (Receiver, SelfServicePlugin, Connection Center, the session engine `wfica32`), Authentication Manager and SSON (sign-in), USB and DV (device redirection: the PIV card reaches the session through these), Desktop Lock, Web Helper, Browser Content Redirection (the `Redirector` sign-in entry), App Protection (service `appprotectionsvc`, manual start: runs only if the VA desktop asks for it), the Device Posture client with deviceTRUST (service `CtxsDPS`, two sign-in entries: device checks a gateway can ask for at sign-in), the updater (service `CWAUpdaterService`; winget and `pc-upgrade` update Citrix too), usage analytics (`AnalyticsSrv`), the Microsoft Teams VDI plugin and Zoom VDI plugin management. The same day (decision 0024): Zoom VDI plugin management removed by hand (`pc-exposure` all `[ok]` afterwards); the Teams VDI plugin still installed, with two Teams packages it had brought (`Microsoft.Teams.SlimCoreVdiFwk` and `Microsoft.Teams.SlimCoreVdiHost`, 2026.40.1.11), now part of the removal step (By hand, once; Teams is used only as the web app inside the VA desktop); and step Harden turns off Citrix's telemetry (HRD-T36 to T39), its updater (HRD-S34: winget updates Citrix) and App Protection (HRD-S35 to S38: the VA desktop does not use it). Zoom taken out of `pc-exposure`'s expected lists.
- 2026-12-21: Firefox Sync brought the extension, and its set-up installed the runtime at 13:18 (Firefox 162.0.1, the same as Firefox itself). Nothing updates the runtime on its own; the update is a by-hand step in `updates.md`, Apps.
- 2026-12-21: `cl` and `cla` added to the profile (decision 0025): clear the screen, then `l` or `l -a`. `cls` was asked for first; it is a built-in alias for `Clear-Host` that scripts use, so it stays as it is. Checked first that no alias, function, cmdlet or program on the laptop is named `cl` or `cla`. Applied by copying the profile to `$PROFILE` (the old copy matched the repo).
- 2026-12-22: `ll`, `la` and `claude` failed in an SSH session: the WinGet links of eza, Claude Code, fastfetch and flashfetch had been made without administrator (an install on 2026-12-20, an upgrade on 2026-12-21), and an administrator session refuses to follow those. The four links were first re-made by hand from an SSH session, outside this runbook (`New-Item -ItemType SymbolicLink` with the same target), and recorded here afterwards. Then `Repair-WingetLink` was added to the profile (decision 0026), with a test that plants such a link; the profile was copied to `$PROFILE` (the old copy matched the repo).
- 2026-12-22: `la` changed from the long list with hidden files to the short one, and `lla` added for the long one (decision 0027), so the four names mean what they mean on Linux. Checked first that nothing on the laptop is named `lla`. Applied by copying the profile to `$PROFILE` (the old copy matched the repo).
- 2026-12-22: `la` in the home folder showed `NTUSER.DAT`, `AppData` and 17 more names that only Windows hides. `la` and `lla` now leave those out and keep the dot files (decision 0028); `cl` and `cla` call `l` and `la`. Applied by copying the profile to `$PROFILE` (the old copy matched the repo).
- 2026-12-22: `lt` added to the profile: eza's tree (`-T`), with the depth (`-L`) as its first argument. Checked first that nothing on the laptop is named `lt`. Applied by copying the profile to `$PROFILE` (the old copy matched the repo).
- 2026-12-22: Oh My Posh stays off in SSH sessions, on purpose (decision 0029). It breaks things: it is a Store (MSIX) package, and a Store program left running in an SSH session locked the desktop out of PowerShell 7 on 2026-12-15 (`ssh.md`, Lessons). It also runs before every prompt, and over SSH it adds only looks and the git branch. Nothing changed on the laptop: the profile has skipped it when `SSH_CONNECTION` is set since 2026-12-20 (decision 0019).
- 2026-12-22: the file lists made the same on Linux and here (decision 0030): `lt` alone stops at two levels, `cls` typed at the prompt clears and then lists, `c` and `cll` added, `cl` removed. Checked first that nothing on the laptop is named `c` or `cll`. Applied by copying the profile to `$PROFILE` (the old copy matched the repo).
- 2026-12-22: one core of commands on Linux and here (decision 0031): `ls` at the prompt, `..` to `....`, `which`, `path` and eight more `x` names added to the profile; duf, lazygit and tealdeer added to `config/apps.json`. Checked first that none of the new names was taken on the laptop. Applied by copying the profile to `$PROFILE` (the old copy matched the repo). The three programs are per-user packages, so `-Apply` in a normal window installs them, not an SSH session (decision 0020). Installed on 2026-12-22 by `-Apply` from a normal window (opened over RustDesk); the check afterwards shows all three `[ok]`. Then `tldr --update`; `xfree` shows the disks (duf), `xhelp tar` the tldr page, and `xgit` runs lazygit. Pester: 44 passed, 1 skipped (the `Repair-WingetLink` test, which runs only in an administrator session).
- 2026-12-22: `xcheat` added on Linux and here (decision 0031). A test fails when the sheet and the `x` table name different commands. Applied by copying the profile to `$PROFILE`.
- 2026-12-22: `xgo` removed on Linux and here: it was a second name for `z`, and from the `x` menu it only went to the home folder.
- 2026-12-22: this runbook brought in line with the profile: `tldr --update` as a by-hand step, the commands for moving around, the sheet as part of adding a tool. The Apps check showed every app `[ok]`, and `$PROFILE` matched the repo.
