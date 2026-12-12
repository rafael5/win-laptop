# Desktop module spec

Dec 12, 2026 · Rafael Richards

## Summary

Windows 11 Pro is made to look and work like the current Windows 10 desktop, without the extras: Windows 10 Start menu and a narrow taskbar at the top, activate-and-raise on mouse-over, and Rainmeter widgets. Everything that defines the desktop lives in this repo and is applied and audited by `scripts/Invoke-Rebuild.ps1 -Step Desktop` (rebuild module spec), so a rebuilt laptop looks the same.

| Feature | Provided by | Kept in the repo as |
| --- | --- | --- |
| Activate and raise window on mouse-over | Windows setting (active window tracking) | Settings in the desktop settings file |
| Classic right-click menus, dark mode, no widgets, ads or recommendations | Windows settings | Settings in the desktop settings file |
| Windows 10 Start menu and taskbar | StartAllBack ($4.99 one-off licence per PC) | Exported StartAllBack settings |
| Desktop widgets | Rainmeter | Skins, layouts and Rainmeter settings |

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
- Its settings, which live in the user's registry, are exported to `config/desktop/startallback.reg` with `Invoke-Rebuild.ps1 -Step Desktop -Export` and re-imported by `-Step Desktop -Apply` on a rebuild. The export leaves out any value whose name suggests a licence, serial, key, activation, owner, email or user, and lists what it left out; check the file with `git diff` before committing.
- App control: allowed by publisher. Firewall: allowed only for its licence and update check, or blocked if offline activation works.
- Trade-off accepted: closed-source software that modifies Explorer.

## 3. Rainmeter widgets

- Installed with winget (Rainmeter is open source).
- The Windows 10 desktop (checked 2026-12-12) runs only Rainmeter's bundled illustro skins: Clock, System and Network. No third-party skins need capturing; only the layout in `Rainmeter.ini`.
- The layout, `config/desktop/rainmeter/Rainmeter.ini` (saved with `-Step Desktop -Export`, without its machine-specific SkinPath), is copied into place by `-Step Desktop -Apply`, unless Rainmeter is running.
- Only skins you have read go in the repo. Skins can run commands and load plugin DLLs, so third-party plugins need an app control rule and a reason in the commit message.
- Automatic update checks off; updates come through winget.
- Firewall: no internet access unless a skin needs it (for example a weather skin), and then only for Rainmeter.

## 4. Before wiping the Windows 10 laptop

Capture the current desktop so it can be rebuilt faithfully:

1. Rainmeter layout: done 2026-12-12 (`config/desktop/rainmeter/Rainmeter.ini`; the skins are Rainmeter's own).
2. Take screenshots of the desktop, Start menu and taskbar, and save them in `docs/desktop/`.
3. Note the WindowBlinds skin's look (colours, title-bar style) so the closest settings can be chosen in Windows 11 dark mode and StartAllBack.

## 5. Acceptance checklist

- [ ] Hovering over a background window activates it and brings it to the front after the set delay
- [ ] Start opens the Windows 10 style menu; the taskbar is a narrow bar at the top with small icons, matching the screenshots
- [ ] Rainmeter shows the same widgets in the same places
- [ ] Right-click in Explorer shows the classic menu
- [ ] Audit reports no drift in the desktop settings
- [ ] Memory integrity and app control remain on with all of the above running
