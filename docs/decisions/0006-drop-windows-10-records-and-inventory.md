# 0006: Drop the Windows 10 records and the inventory tooling

Date: 2026-12-12
Status: accepted

## Decision

After the clean install, everything that described or served the old Windows 10 install is removed from the repo: the baseline-0 inventory, its reports and app triage (`config/apps-decisions.json`), the Windows 10 desktop screenshots, the pre-wipe file scan (`Find-ValuableFiles.ps1`), and the inventory script, module, tests, spec and runbook. The rule that baseline-0 is never edited is dropped with it.

## Why

- The old install is gone and nothing from it was carried over (decision 0005), so its records no longer guide any work.
- The rebuild script's checks (each step without `-Apply`) already show whether the laptop matches the repo, so a separate inventory is machinery the repo doesn't need (CLAUDE.md, keep it simple).

## Consequences

- The removed files stay in git history, before the commit that adds this record.
- The backup and restore spec checks a restored laptop with the rebuild steps' checks instead of an inventory diff.
