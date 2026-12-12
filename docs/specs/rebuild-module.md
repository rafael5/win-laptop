# Rebuild module spec

Dec 12, 2026

## Summary

`scripts/Invoke-Rebuild.ps1` turns a clean Windows 11 Pro install into the laptop described by this repo (decision 0005). It is run step by step from an administrator Windows Terminal, in the order of `docs/runbooks/clean-install-windows-11.md`. Every step first reports what it would change; nothing changes without `-Apply`. Run a step again after applying it: a clean audit means the laptop matches the repo.

Helpers live in `scripts/modules/Rebuild.psm1`. Its pure functions (plans, comparisons, the `.wslconfig` text, digest checks, the `.reg` filter, the settings merge) are tested in `tests/Rebuild.Tests.ps1`, which also checks that the config files parse and are consistent. Runs on Windows PowerShell 5.1 and PowerShell 7. Logs go to `%ProgramData%\win-laptop\logs`.

Hardening is a separate module, written after the base install works (hardening spec).

## Steps

| Step | Reads | Does with -Apply | Admin |
| --- | --- | --- | --- |
| Apps | `config/apps.json`, `config/appx-remove.json` | Installs each winget app missing from `winget export`. Installs RustDesk (not in winget) from its latest GitHub release `.msi`, only if its SHA-256 matches the digest GitHub publishes for the asset. Removes listed Store packages for all users and from the provisioned image, so new accounts don't get them. A package that refuses removal is reported, not fatal. | Yes |
| Firmware | Dell Command \| Update | Lists available BIOS, firmware and driver updates (`dcu-cli /scan`); applies them with no automatic restart, suspending BitLocker for one restart if it is on. | Yes |
| Desktop | `config/desktop/settings.json`, `startallback.reg`, `rainmeter/Rainmeter.ini` | Sets each desktop setting that differs (registry, or SystemParametersInfo for hover activation). Imports StartAllBack's saved settings. Copies the Rainmeter layout, unless Rainmeter is running (it would overwrite the file on exit). | Only for HKLM settings |
| Desktop -Export | Live settings | Saves StartAllBack's settings (`HKCU\Software\StartIsBack`) to `config/desktop/startallback.reg`, leaving out any value whose name suggests a licence, serial, key, activation, owner, email or user, and lists what it left out. Saves `Rainmeter.ini` without its machine-specific SkinPath. | No |
| Terminal | `config/terminal/settings.json` | Merges the managed keys into Windows Terminal's `settings.json` (a dotted key such as `profiles.defaults` names a nested object); other settings and profiles are kept. The old file is kept beside it as `.bak-<time>`. | No |
| VSCode | `config/vscode/extensions.json` | Installs missing extensions with VS Code's own `code.cmd`, found where its installers put it. | No |
| Wsl | `config/wsl/wsl.conf` | Turns on the WSL platform if needed (`wsl --install --no-distribution`, then restart and run again). Writes `%USERPROFILE%\.wslconfig`. Installs the distro (default `Ubuntu-24.04`), which asks for a Linux user name and password. Writes `/etc/wsl.conf` (sent base64-encoded). Makes the distro's disk sparse. Runs the toolkit's `setup-wsl-vista-dev.sh` inside Ubuntu (Docker, the toolkit, the disposable VistA `myvista`), unless the image `vehu-dev:ready` is already there. `-VistaSetupArgs` passes options such as `--port 9431`. | Yes |
| VistaForge | GitHub releases of `vista-forge/toolkit-releases` | Runs the toolkit's own `install-windows.ps1`: checks the zip against SHA256SUMS, installs to `%LOCALAPPDATA%\vista-forge-toolkit\<version>`, puts `m` and `v` on the user Path, installs the VS Code extensions (M Language Tools, VistA Compass, VistA Atlas). `-ToolkitVersion` pins a release. | No (installs for the current user) |

### .wslconfig

Computed from the hardware (dev environment spec): memory is half the total, at least 8 GB but leaving Windows at least 4 GB; processors are all but two (at least two); `networkingMode=mirrored`, `vmIdleTimeout=-1`, `firewall=true`. On the Latitude 5320 (32 GB, 8 threads): 16 GB and 6 processors.

### Store packages removed

`config/appx-remove.json` lists the bundled extras agreed on 2026-12-12 (Xbox, Solitaire, Mixed Reality, 3D Viewer, People, Maps, Wallet, Tips, Get Help, Feedback Hub, Weather, Office hub, Mail and Calendar, Groove/Media Player, Movies & TV, Cortana, Dev Home, Outlook (new), Phone Link, Cross Device, Alarms, Skype) plus their Windows 11 counterparts (Clipchamp, News, Bing search, Copilot, Xbox app, Power Automate, To Do, Family, Teams). Tests make sure the Store, App Installer, Terminal and Calculator are never on it.

## Rules the scripts follow

- **Audit first.** Without `-Apply` (or `-Export`) a step only reads.
- **No self-elevation.** A step that needs administrator rights stops and says so.
- **Nothing secret in the repo.** The answer file holds no password; StartAllBack's licence stays in the password manager and is filtered out of exports.
- **Downloads are checked.** RustDesk against GitHub's asset digest; the toolkit by its own SHA256SUMS check.
- **Third-party installers are used unchanged.** The toolkit's own scripts install it, so the laptop is tested the way users install it.

## Answer file

`config/install/autounattend.xml` answers only the out-of-box pass: US English, Eastern time, local administrator `rafael` with no password, Microsoft account screens hidden, recommended diagnostic settings off. Edition, product key and disk are chosen by hand. The first sign-in sets a flag that forces a password at the next sign-in; the runbook sets one at once.
