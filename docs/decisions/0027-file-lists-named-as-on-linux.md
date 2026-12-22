# 0027: l, la, ll and lla named as on Linux

Date: 2026-12-22
Status: accepted

## Context

Decision 0018 gave the profile three file lists drawn by eza: `l` (short), `ll` (long) and `la` (long, with hidden files). Rafael asked for the names to mean what they mean on Linux, where `la` is the short list with hidden files, and for a fourth, `lla`.

## Decision

In `config/powershell/profile.ps1`, drawn by eza as before:

| Name | As on Linux | Shows |
| --- | --- | --- |
| `l` | `ls` | short list |
| `la` | `ls -a` | short list, with hidden files |
| `ll` | `ls -l` | long list |
| `lla` | `ls -la` | long list, with hidden files |

This replaces the meaning decision 0018 gave `la`. The rest of 0018 stands: new names only, `ls` itself unchanged.

## Why

- The same four names do the same thing on minty and on the laptop, at the desk and over SSH.
- `lla` was free: no alias, function, cmdlet or program on the laptop had the name (checked 2026-12-22).

## Consequences

- `la` no longer shows sizes and dates: type `lla`.
- `cla` (decision 0025) is now exactly "clear the screen, then `la`".
- A test in `tests/Rebuild.Tests.ps1` lists a folder with each of the four.
