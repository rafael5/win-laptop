# Desktop

How the desktop looks and behaves: like Windows 10, without the extras. Rebuild step **Desktop**, plus a few by-hand parts.

| | |
| --- | --- |
| Config | `config/desktop/settings.json` (IDs DSK-01 to DSK-10) |
| Admin | no: run it in your own account (the settings are per user) |
| Needs | apps installed (`apps.md`: StartAllBack, XMeters) |
| Spec | desktop module spec |

The step sets mouse-over window activation, the classic right-click menu, **light mode**, no ads, tips or suggestions, file extensions and hidden files shown, Explorer opening to This PC, Windows Terminal as the default terminal.

## Run

```powershell
.\scripts\Invoke-Rebuild.ps1 -Step Desktop
.\scripts\Invoke-Rebuild.ps1 -Step Desktop -Apply
.\scripts\Invoke-Rebuild.ps1 -Step Desktop
```

Sign out and back in afterwards to see every change.

## By hand, once

1. **No widgets:** `gpedit.msc` > Computer Configuration > Administrative Templates > Windows Components > Widgets > **Allow widgets** > **Disabled**. **Watch out:** a script can't set this; Windows refused the write even as administrator (User Choice Protection Driver).
2. **StartAllBack:** enter the licence (from Proton Pass); Windows 10 Start menu and taskbar; taskbar at the top, small icons.
3. **XMeters:** right-click the taskbar > Toolbars > XMeters (after StartAllBack).
4. **Folder toolbars:** right-click the taskbar > Toolbars > New toolbar, once for each folder. The third needs Ubuntu running (`wsl-vista.md`).
   ```text
   C:\Users\rafael
   C:\Users\rafael\Desktop
   \\wsl.localhost\Ubuntu-24.04\home\rafael
   ```
5. **Windows Terminal:** Settings > Startup > Default profile > **PowerShell** (PowerShell 7, not "Windows PowerShell") > Save. Then Settings > Defaults > Appearance > Font face > **JetBrainsMono NF** > Save (the Nerd Font from `apps.md`; Yazi and btop draw their icons with it). The rebuild steps still run in Windows PowerShell 5.1 (the runner sees to it).

## Change it

Edit the value in `config/desktop/settings.json` (and the table in the desktop module spec), then check and `-Apply`. Example: the theme is DSK-05a and DSK-05b (`AppsUseLightTheme`, `SystemUsesLightTheme`: 1 light, 0 dark).

## Lessons

- 2026-12-12: the widgets policy failed from the script and became the gpedit step above.
- 2026-12-13: the repo asked for dark mode, but light was wanted; DSK-05a and DSK-05b now ask for light. A change made in Settings instead of the repo shows up as `[change]` at the next check: put it in the repo, or the step sets it back.
- 2026-12-15: the Task View button was found back on the taskbar (DSK-06b `[change]`); it is kept, so DSK-06b now asks for it on.
