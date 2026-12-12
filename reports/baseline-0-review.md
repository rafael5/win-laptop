# Review of inventory baseline-0

Reviewed 2026-12-12. Source: `config/inventory/baseline-0/`, `reports/inventory-baseline-0.md`.

## Summary

All 18 categories were captured. Three findings change the plan:

1. **The laptop runs Windows 10, not Windows 11.** It is Windows 10 Pro 22H2, build 19045.5487 (February 2025 patch level), on a Dell Latitude 5320 (11th-gen Intel, TPM 2.0, 32 GB). Windows 10 support ended on 2025-10-14; security updates now come only through the Extended Security Updates (ESU) program, which runs to 2027-10-12 for enrolled devices. The build number suggests the laptop has not installed updates for many months.
2. **Secure Boot is off.** TPM is present and ready.
3. **Several programs are long out of support** and are known attack surface (list below).

## Recommendation: clean install of Windows 11 Pro

The Latitude 5320 meets Windows 11's hardware requirements. The specs already plan a clean install with a local account, and the hardening spec is written for Windows 11. Doing that now, rather than hardening Windows 10:

- puts the laptop back on normal, supported security updates;
- avoids carrying old software and leftovers onto the hardened system;
- is the first real test of the restore runbook (the baseline already lists every app).

Until then: enrol in ESU (Settings > Windows Update) and install all pending updates, and remove the high-risk programs below.

## Programs to review first

| Program | Concern | Suggested decision |
| --- | --- | --- |
| QuickTime for Windows | Unsupported since 2016 with known unpatched remote-code-execution flaws; US-CERT's only mitigation is to uninstall it | remove |
| Adobe Acrobat 9 (Acrotray, Speed Launcher) | Unsupported for over a decade; PDF readers are a common attack route | remove (use SumatraPDF or a current reader) |
| Adobe CS4 (Bridge, Service Manager) | Unsupported since the early 2010s; starts at sign-in | remove, or investigate if still needed |
| CCleaner (service, scheduled tasks, startup, auto-update) | Runs with high privilege and phones home; a past release shipped malware through its own update channel | remove |
| Firefox Nightly | Pre-release builds; background update and default-browser agent tasks | remove; use Firefox release |
| WindowBlinds (Stardock) | Hooks into every process to restyle the UI; conflicts with app control and memory integrity | remove |
| H+H VC5 virtual CD (VC5Player, VC5SecS) | Old disk-image driver software | investigate |
| RFA agent (`rfagent.exe`, starts for all users) | Unknown remote agent | investigate before anything else |
| Citrix Workspace 2405 (6 services and startup items) | Large attack surface; only needed for a specific remote workplace | investigate (keep only if used) |
| Bonjour, InstallShield driver, FLEXnet licensing | Leftovers from old installers | investigate |
| Plex Media Server (service, auto-update, starts at sign-in) | Network-facing server on a travel laptop | investigate; better on Mint or the Pi |
| Docker Desktop, VirtualBox | Overlap with WSL2 and Hyper-V; Docker adds a privileged service | investigate |
| ProtonVPN | A second VPN beside Tailscale can break routing | investigate (keep only if needed) |
| Google Drive, Proton Drive, OneDrive | Three sync clients; specs say GitHub and restic replace cloud sync | investigate |

## Other observations

- **Browser extensions:** 82 across Firefox Nightly (38), Chrome (25), Firefox release (17) and Edge (2). The hardening spec allows uBlock Origin and a password manager only.
- **Startup:** 34 entries, many from the programs above. Removing those programs clears most of them.
- **Script fixes found by this run** (inventory 0.1.1): WSL tool versions were masked by a message from the bash profile; VS Code counted old extension versions left on disk; the manifest wrongly reported uncommitted repo changes. Re-run Capture after updating to get clean `wsl-tools` and `vscode-extensions`.
- **Git identity:** the baseline commit's author email is `you@example.com`. Set your real or GitHub no-reply address with `git config --global user.email`.

## Next decisions

1. Rebuild on Windows 11 now, or harden Windows 10 under ESU first.
2. Keep, remove or investigate for each of the 157 apps (`reports/apps-decisions-proposed-baseline-0.json`).
