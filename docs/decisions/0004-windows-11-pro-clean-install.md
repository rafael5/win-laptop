# 0004: The laptop runs Windows 11 Pro, clean installed

Date: 2026-12-12
Status: accepted

## Decision

The laptop is rebuilt with a clean install of Windows 11 Pro from Microsoft's own media, set up offline with a local account. It activates with the laptop's existing Windows 10 Pro licence at no cost. Extras are removed by the hardening scripts, not by a modified installer.

## Why

- The vista-forge toolkit's users are on Windows laptops, so the developer's own laptop should be Windows too.
- Windows 10 22H2 is past mainstream support (security updates only through ESU to 2027-10-12), and the baseline showed the laptop far behind on updates.
- A clean install drops the unsupported software found in baseline-0 and is the first real test of the restore runbook.

## Options not taken

- Windows 11 Enterprise LTSC: the most minimal official edition, but sold only through volume licensing to organizations.
- Modified images such as tiny11: unknown changes and possible update breakage; incompatible with an audited setup.
- Linux Mint on the laptop with Windows in a VM: best for control, but the toolkit's audience is on Windows.
- Hardening Windows 10 in place: carries old software and leftovers onto the hardened system.
