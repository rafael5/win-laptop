# 0003: All git repos live under ~/git/<owner>/<repo>

Date: 2026-12-12
Status: accepted

## Decision

Every clone of a GitHub repo lives at `~/git/<owner>/<repo>`, on every machine:

| Machine | Path for this repo |
| --- | --- |
| Windows laptop | `$HOME\git\rafael5\win-laptop` |
| WSL on the laptop | `~/git/rafael5/win-laptop` (Linux home, never under `/mnt/c`) |
| Linux Mint | `~/git/rafael5/win-laptop` |

`<owner>` is the GitHub account or organization (for example `rafael5`, `vista-forge`, `vista-dev`, `m-dev-tools`).

## Why

- The path mirrors GitHub, so the owner is visible and same-named repos in different organizations never clash.
- One path works everywhere, so scripts, runbooks and restores can rely on it.
- A rebuild can clone a list of `owner/repo` entries straight into place.

## Rules

- Only clones go under `~/git`; no downloads or other files.
- On Windows, `~\git` is never inside OneDrive or another synced folder.
- No spaces or capital letters in folder names.
- Existing workspaces elsewhere (such as the vista-forge workspace on Mint) move here when convenient; new clones go here from now on.
