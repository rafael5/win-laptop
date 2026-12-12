# Run the inventory

The inventory is read-only: it records what is on the laptop and changes nothing. Spec: `docs/specs/inventory-module.md`.

## Before the first run

1. Clone the repo on the laptop to `$HOME\git\rafael5\win-laptop` (decision 0003), using Git for Windows over HTTPS:

   ```powershell
   New-Item -ItemType Directory -Path "$HOME\git\rafael5" -Force | Out-Null
   git clone https://github.com/rafael5/win-laptop.git "$HOME\git\rafael5\win-laptop"
   ```

2. Sign in as your daily user at least once, so that account's settings are loaded.
3. Optional but recommended: install the `Microsoft.WinGet.Client` PowerShell module. With it, winget apps are listed by name and linked to the matching entries in Windows' installed-programs list. Without it, winget apps appear by ID only.

## Capture

Open PowerShell **as administrator** and go to the repo folder (`Set-Location "$HOME\git\rafael5\win-laptop"`). The script is not signed yet, so allow it for this one process:

```powershell
Set-ExecutionPolicy -Scope Process -ExecutionPolicy Bypass
.\scripts\Invoke-Inventory.ps1 -Mode Capture -Label baseline-0 -UserName <your-windows-user>
```

- `-Label` defaults to today's date; use `baseline-0` only for the very first capture. `baseline-0` can never be overwritten.
- `-WslDistro` defaults to `Ubuntu-24.04`. Use `-SkipWsl` if WSL isn't set up yet.
- `-IncludeFonts` adds fonts installed by apps or by the user.
- A full capture should take under 5 minutes. A log is written to `%ProgramData%\win-laptop\logs`.

Output:

| Path | Holds |
| --- | --- |
| `config/inventory/<label>/` | One JSON file per category, `apps.json` (combined app list) and `manifest.json` |
| `reports/inventory-<label>.md` | Readable summary: category status, item counts, warnings, app table |

Read the summary. Categories marked `skipped` are not present on this machine (for example WSL not installed). Anything marked `failed` needs a look before committing.

## Classify apps

```powershell
.\scripts\Invoke-Inventory.ps1 -Mode Classify -Label baseline-0
```

This writes `reports/apps-decisions-proposed-baseline-0.json` with an entry for every app that has no decision yet. For each entry set `decision` to `keep`, `remove` or `investigate`, add a one-line `reason`, then copy the entries into `config/apps-decisions.json`. The keep list becomes the install list for a rebuild.

## Compare captures

```powershell
.\scripts\Invoke-Inventory.ps1 -Mode Capture
.\scripts\Invoke-Inventory.ps1 -Mode Diff
```

Without `-From`/`-To`, Diff compares the newest capture with the newest **committed** capture before it. The report `reports/diff-<from>-to-<to>.md` starts with what needs review: new apps without a decision, and new services, scheduled tasks, startup items, browser extensions and VS Code extensions.

## Commit

```powershell
git add config/inventory/<label> reports/inventory-<label>.md
git commit -m "Inventory <label>"
git push
```

Commit `baseline-0` and the decisions file. Later captures are worth committing when something changed on purpose (an app added or removed), so the next Diff compares against it.
