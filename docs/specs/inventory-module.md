# Inventory module spec

Dec 12, 2026 · Rafael Richards

## Purpose

The inventory module records what is on the laptop, in a form that can be committed, compared and used to rebuild it. It is read-only: it never installs, removes or changes anything. Its first run produces `baseline-0`, the record of the laptop before any hardening. Every later run is compared with the last committed inventory to show what changed.

It serves three other parts of the plan:

| Consumer | Uses the inventory to |
| --- | --- |
| App decisions (keep, remove, investigate) | Build the install list and the remove list |
| Weekly Audit | Report software installed or removed since the last commit |
| Restore | Prove a rebuilt laptop matches the last baseline |

## Modes

| Mode | Does | Writes |
| --- | --- | --- |
| Capture | Collects every category below | A new dated folder under `config/inventory/`, plus a readable summary in `reports/` |
| Diff | Compares a capture with the last committed one (or any two captures) | A diff report in `reports/`: added, removed, changed, per category |
| Classify | Lists every app not yet marked keep, remove or investigate | Proposed entries for the decisions file, for you to review |

Capture runs from an elevated session (admin) so it can read machine-wide data, and also collects per-user data for the account you name.

## What is collected

| Category | Source | Key fields |
| --- | --- | --- |
| winget-managed apps | winget's export and list output | Package ID, version, source |
| All installed programs | Uninstall registry entries in both 64-bit and 32-bit views, machine-wide and per user | Name, version, publisher, install date, install location, scope (machine or user) |
| Store and built-in app packages | Installed app packages, for all users and the named user | Package family name, version, publisher, whether removable |
| Windows optional features | Optional feature list | Name, state |
| Windows capabilities | Capability list | Name, state |
| WSL | Installed distros | Name, WSL version, default distro, state |
| Inside WSL (named distro) | The distro's package manager and tool versions | Installed packages, versions of key tools (Go, Node, git, Claude Code) |
| VS Code extensions | VS Code on Windows and in WSL | Extension ID, version, side (Windows or WSL) |
| Browser extensions | Firefox, Brave, Edge profile folders | Browser, profile, extension ID, name, version, enabled |
| Services | Non-Microsoft services | Name, display name, start mode, binary path, account |
| Scheduled tasks | Tasks outside Microsoft's own folders | Path, name, author, action, trigger, enabled |
| Startup items | Run and RunOnce keys, startup folders | Location, name, command |
| Drivers | Non-Microsoft drivers | Name, provider, version, date |
| Firmware and hardware | System and BIOS information | Manufacturer, model, BIOS version, Secure Boot state, TPM state |
| Environment | System and user PATH, user environment variables | Name, value (after redaction) |
| Windows build | OS information | Edition, version, build number |
| Fonts (optional) | Installed font files not from Windows | File name, family |

## Output format

- One JSON file per category, sorted by a stable key (package ID, name or path), so a diff in git shows real changes and not reordering.
- A `manifest.json` per capture: date, machine name, Windows build, script version, the git commit of the repo used, and a checksum of each category file.
- Install dates and other fields that change without meaning (last-used times, cache sizes) are left out, so they don't create noise.
- A Markdown summary: counts per category and a table of apps by source.

Folder layout:

| Path | Holds |
| --- | --- |
| `config/inventory/baseline-0/` | The first capture, never edited |
| `config/inventory/YYYY-MM-DD/` | Later captures that you choose to commit |
| `config/apps-decisions.*` | Each app's decision: keep, remove or investigate, with a one-line reason |
| `reports/inventory-YYYY-MM-DD.md` | Readable summaries and diff reports |

## Secrets and personal data

The inventory is committed to a private repo, but it still must not carry secrets.

- Environment variable values are checked against patterns for tokens, keys and passwords (for example names containing TOKEN, KEY, SECRET, PASSWORD, or values that look like keys). Matches are stored as `<redacted>` with the variable name kept.
- Scheduled task and startup commands are checked the same way, since command lines sometimes contain credentials.
- No file contents are read, only names and metadata.
- Browser history, cookies and saved passwords are never touched; only the extension list is read.
- Capture fails safe: if redaction can't run, the category is skipped and flagged, not written raw.

## Matching and duplicates

The same app often appears in several sources (winget, the uninstall registry, Store packages). The module links them:

1. winget package ID is the preferred identity.
2. Otherwise publisher plus normalized name.
3. Apps found in several sources appear once in the summary, with all their sources listed.
4. Apps with no winget match are marked "manual install" so the restore runbook can say where they come from.

## Diff rules

| Change | Reported as |
| --- | --- |
| Item present now, not before | Added |
| Item present before, not now | Removed |
| Same item, different version | Updated (old and new version) |
| Same item, other field changed (start mode, enabled, path) | Changed (field, old, new) |

The Audit run treats any added app without a decision, any new service, scheduled task or startup item, and any new browser or VS Code extension as needing your review.

## Edge cases

- Per-user installs (common for VS Code, Git tools and the vista-forge toolkit) are captured for the named user, and for the test account when asked.
- If winget is missing or broken, its category is flagged and the other sources still run.
- If WSL is not running, the module starts the named distro, reads it, and leaves it as it found it.
- Windows Sandbox state is not inventoried; it resets on close.
- Enforced app control must allow the signed inventory script; this is covered by the hardening spec's script-signing rule.

## Acceptance criteria

- Two captures taken a minute apart, with nothing changed, produce identical category files.
- Every program listed in Settings > Apps appears in the capture.
- No unredacted secret appears in any file (checked by a test that plants fake secrets in environment variables and task commands).
- The capture runs without network access.
- A full capture finishes in under 5 minutes.
- Diff correctly reports an app installed and then removed between two captures.

## First run checklist

1. Run Capture as admin, naming your daily user account.
2. Read the summary; check nothing looks missing.
3. Commit `baseline-0` and the summary.
4. Run Classify and fill in a decision for every app.
5. Commit the decisions file. The keep list then becomes the install list for restore.
