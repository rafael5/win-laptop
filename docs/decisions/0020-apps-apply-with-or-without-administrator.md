# 0020: Step Apps applies with or without administrator; Firefox from winget

Date: 2026-12-20
Status: accepted

## Context

On 2026-12-20 `-Step Apps -Apply` in an administrator window could not install eza: winget (1.30) refuses a portable, per-user package there (exit -1978335107, "not permitted from an administrator context on packages installed within the user scope"). The step demanded an administrator window for `-Apply`, so no window could install eza through it. The other single-file terminal tools (bat, fd, ripgrep...) are the same kind of package and had first been installed by hand from a normal window; a rebuild would have failed for all of them.

The same day an audit found Firefox installed from the Microsoft Store and missing from `config/apps.json`.

## Decision

- **`-Apply` no longer demands an administrator window.** It installs what the window allows and names what is left:
  - administrator window: every app except the per-user ones, RustDesk's `.msi`, the Store-app removals;
  - normal window: the per-user apps. RustDesk and the Store-app removals are left alone.
- **A new machine runs `-Apply` twice:** administrator first, then a normal window.
- **Firefox is winget's `Mozilla.Firefox`** (Mozilla's own installer), in `config/apps.json`. The Store copy is removed.

## Why

- The least machinery: no list of which apps are per-user to keep in step with winget; winget's own exit code says so.
- The step still never elevates by itself (CLAUDE.md rule 2), and a normal window still cannot remove Store apps for all users.
- Firefox from winget is rebuilt by the step and updated by `pc-update`; the Store copy was neither in the repo nor covered by the install sources in the hardening spec.

## Consequences

- In a normal window, an app that needs administrator shows a UAC prompt for each such app. Run the administrator window first and only the per-user apps are left.
- The Store Firefox keeps its profile inside the package folder; removing the package deletes it. Copy it out first (`apps.md`, Watch out).
- The `python.exe`/`python3.exe` Store stubs stay: the laptop tests code developed on the Linux Mint server and has no need for its own Python yet.
