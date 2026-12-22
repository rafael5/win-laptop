# 0028: la and lla leave out what only Windows hides

Date: 2026-12-22
Status: accepted

## Context

Decision 0027 made `la` and `lla` the lists "with hidden files". On Linux that means names starting with a dot. eza on Windows also counts every file with the Hidden attribute, so `la` in the home folder showed 19 more names: `NTUSER.DAT` and its logs, `ntuser.ini`, `AppData`, `IntelGraphicsProfiles`, and the old links such as `My Documents` and `Start Menu`. Rafael asked not to see these.

## Decision

`la` and `lla` show the names that start with a dot, and leave out a name that Windows hides and that does not start with one. A dot name that Windows also hides (`.git`) is shown.

eza has no option for this. The profile reads the hidden names of the folders about to be listed (`Get-ChildItem -Hidden`; the current folder when none is named) and passes them to eza's `--ignore-glob` (`Get-WindowsHiddenIgnore` in `config/powershell/profile.ps1`).

## Why

- The lists read as they do on Linux: the dot files, and nothing Windows keeps for itself.
- A fixed list of names (`NTUSER*`) was the alternative: shorter, but it misses `AppData`, the old links and whatever another folder hides.

## Consequences

- To see what Windows hides: `ls -Force`, or `eza -a`.
- The names are read from the folders named, not from the ones below them: in a tree (`la -T`) a hidden file deeper down still shows, unless it shares a name with one above.
- `la -I <pattern>` replaces the profile's pattern (eza keeps the last one), so those names show again.
- `cl` and `cla` now call `l` and `la`, so `cla` leaves the same names out.
- A test in `tests/Rebuild.Tests.ps1` lists a folder holding a dot file, a hidden dot file and two files only Windows hides.
