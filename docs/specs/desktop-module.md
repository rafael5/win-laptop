# Desktop module spec

Dec 12, 2026 · Rafael Richards

## Summary

Windows 11 Pro is made to look and work like the current Windows 10 desktop, without the extras: Windows 10 Start menu and a narrow taskbar at the top, activate-and-raise on mouse-over, and system meters in the taskbar. Everything that defines the desktop lives in this repo and is applied and audited by `scripts/Invoke-Rebuild.ps1 -Step Desktop` (rebuild module spec), so a rebuilt laptop looks the same.

| Feature | Provided by | Kept in the repo as |
| --- | --- | --- |
| Activate and raise window on mouse-over | Windows setting (active window tracking) | Settings in the desktop settings file |
| Classic right-click menus, dark mode, no widgets, ads or recommendations | Windows settings | Settings in the desktop settings file |
| Windows 10 Start menu and taskbar | StartAllBack ($4.99 one-off licence per PC) | Set up by hand once; installed by the Apps step |
| CPU, memory and network meters in the taskbar | XMeters | Set up by hand once; installed by the Apps step |

Window shade (rolling a window up to its title bar) was dropped on 2026-12-12: it needed AutoHotkey, which is not part of the install.

WindowBlinds is not used: it restyles the interface by hooking into running programs, which conflicts with memory integrity and app control, and it often breaks after Windows updates.

## 1. Windows settings

Kept in `config/desktop/settings.json` (registry values, or SystemParametersInfo for DSK-01 to DSK-03) and applied by `Invoke-Rebuild.ps1 -Step Desktop -Apply`; the step without `-Apply` reports any drift. DSK-06a is a machine policy (HKLM) and needs an administrator window.

| ID | Setting | Value |
| --- | --- | --- |
| DSK-01 | Activate a window by hovering over it | On |
| DSK-02 | Raise the hovered window to the front | On |
| DSK-03 | Hover delay | 200 ms (as on the Windows 10 desktop, checked 2026-12-12) |
| DSK-04 | Classic (Windows 10) right-click menu in Explorer | On |
| DSK-05 | Apps and system theme | Dark |
| DSK-06 | Widgets, Task View button, Copilot button, search box on taskbar | Off |
| DSK-07 | Start recommendations, tips, suggested apps, lock-screen ads | Off |
| DSK-08 | Show file extensions and hidden files in Explorer | On |
| DSK-09 | Explorer opens to | This PC |
| DSK-10 | Default terminal app | Windows Terminal |

## 2. Windows 10 Start menu and taskbar: StartAllBack

- Installed with winget from its official package; licence key kept in the password manager, never in the repo.
- Configured once by hand to match the current desktop: Windows 10 style Start menu, Windows 10 style taskbar **at the top of the screen with small icons** (a narrow bar, as on the Windows 10 desktop checked 2026-12-12), the Explorer ribbon if wanted. Windows 11's own taskbar cannot be moved to the top; StartAllBack's can.
- **Folder toolbars** in the taskbar, as on the Windows 10 desktop (right-click the taskbar > Toolbars > New toolbar, once each):
  - `rafael`: `C:\Users\rafael`, the Windows user folder
  - `Desktop`: `C:\Users\rafael\Desktop`
  - `rafael` (WSL): `\\wsl.localhost\Ubuntu-24.04\home\rafael`, the Linux home folder (assumes the Linux user is `rafael`). It opens only while Ubuntu is running; after a restart it may be empty until WSL starts.
- Its settings are not kept in the repo: it is set up by hand once after each install (a few clicks; the runbook lists them).
- App control: allowed by publisher. Firewall: allowed only for its licence and update check, or blocked if offline activation works.
- Trade-off accepted: closed-source software that modifies Explorer.

## 3. System meters in the taskbar: XMeters

- CPU, memory and network meters in the top taskbar, as on the Windows 10 desktop. No widgets on the desktop itself (Rainmeter dropped 2026-12-12).
- Installed with winget (`Entropy6.XMeters`); turned on by hand once: right-click the taskbar > Toolbars > XMeters.
- XMeters is a taskbar band. Windows 11's own taskbar has no bands; StartAllBack's Windows 10 taskbar is expected to host it. Check this on the new install; if it does not work, look for another taskbar meter then.
- The wallpaper is left at the Windows 11 default.
## 4. Before wiping the Windows 10 laptop

Capture the current desktop so it can be rebuilt faithfully:

1. Screenshots: done 2026-12-12 (`docs/desktop/windows10-*.jpg`; a work thumbnail in the Start menu is greyed out). They show the taskbar at the top with folder toolbars (Desktop, rafael, My Drive, and the WSL home folder; My Drive goes with Google Drive), the old search box, and Windows' own wallpaper `C:\Windows\Web\Wallpaper\Theme1\img3.jpg`.
2. Note the WindowBlinds skin's look (colours, title-bar style) so the closest settings can be chosen in Windows 11 dark mode and StartAllBack.

## 5. Acceptance checklist

- [ ] Hovering over a background window activates it and brings it to the front after the set delay
- [ ] Start opens the Windows 10 style menu; the taskbar is a narrow bar at the top with small icons, matching the screenshots
- [ ] XMeters shows CPU, memory and network in the top taskbar
- [ ] Folder toolbars rafael, Desktop and the WSL rafael home open their folders
- [ ] Right-click in Explorer shows the classic menu
- [ ] Audit reports no drift in the desktop settings
- [ ] Memory integrity and app control remain on with all of the above running
