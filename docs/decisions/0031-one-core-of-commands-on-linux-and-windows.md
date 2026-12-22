# 0031: One core of commands on Linux and Windows

Date: 2026-12-22
Status: accepted (revises decisions 0018 and 0030 on `ls`; extends 0015)

## Context

Rafael moves between the Linux Mint server and this laptop and wants one common core of commands. Decision 0030 did it for the file lists. At this prompt `ls` had been typed 59 times and `l` 26, and `ls -la` failed.

## Decision

- **The `x` names are the core, on both machines.** Added: `xfree`, `xgit`, `xtrash`, `xopen`, `xpaste`, `xports`, `xip`, `xhelp`, `xcheat`. Removed: `xgo` (decision 0015), a second name for `z`. On Linux the same table is in `aliases/base-aliases` in the `zmint` repo, whose other aliases were retired.
- **`ls` typed at the prompt is the Linux list**, drawn by eza. It stays `Get-ChildItem` in a script, in a pipe, in an assignment or brackets, and with an option of `Get-ChildItem` (`ls -Force`).
- `..`, `...`, `....` (up, clear, list), `which` and `path` are added, as on Linux.
- `rm`, `cp`, `mv` and `cat` are left alone.

## Why

- Decision 0018 left `ls` alone for the sake of scripts. A function can tell a typed command from a script's, as `cls` already does (decision 0030), so both can be had.
- Two short tables with the same names are less to look after than a shared file two shells would have to read. A test in each repo holds the list of names.
- `xtrash` goes through the Windows shell (`Shell.Application`). .NET's `SendToRecycleBin` was tried first: over SSH it deleted the files for good (found by the test, 2026-12-22).

## Consequences

- `rm` still differs: the trash on Linux, for good here. `xtrash` is safe on both. `cp` and `mv` ask before overwriting on Linux only.
- `ls` in the middle of a typed block (`if (...) { ls }`) is `Get-ChildItem`.
- A name added to one table is added to the other.
