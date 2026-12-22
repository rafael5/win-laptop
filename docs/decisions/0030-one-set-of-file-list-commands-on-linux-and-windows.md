# 0030: One set of file list commands on Linux and Windows

Date: 2026-12-22
Status: accepted (revises decision 0025; revised by decision 0031 on `ls`)

## Context

Rafael moves between the Linux Mint server and this laptop and wants the same file list commands on both, with Linux as the model. `cls` clears and lists on Linux and only cleared here; `lt` existed only here.

## Decision

- Both machines draw the lists with eza, with the same options: `l`, `la`, `ll`, `lla`, `lt`, `c`, `cls`, `cla`, `cll`. On Linux they are in `aliases/base-aliases` in the `zmint` repo.
- `cls` typed at the prompt clears the screen, then runs `l`. Called from a script it only clears, as before.
- `c` (clear) and `cll` (clear, then `ll`) are added. `cl` is removed: `cls` replaces it.
- `lt` alone stops at two levels; `lt 3` is three.
- `ls` stays `Get-ChildItem` here (decision 0018); `l` is the name to use on both.

## Why

- Decision 0025 left `cls` alone because scripts call it. PowerShell tells a function whether it was typed or called by a script (`$MyInvocation.CommandOrigin`), so both can be had.
- Every level of a large folder is too long to read.

## Consequences

- `clear` is still plain `Clear-Host`.
- `cl` no longer hides `cl.exe`, the Microsoft C/C++ compiler, if that is ever installed.
