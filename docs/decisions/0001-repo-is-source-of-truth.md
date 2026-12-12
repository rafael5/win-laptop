# 0001: This repo is the single source of truth for the laptop

Date: 2026-12-12
Status: accepted

## Decision

All specifications, knowledge, configuration and scripts that define or manage the Windows laptop live in the private GitHub repo `rafael5/windows-laptop`, from the start. The Markdown files in `docs/specs/` are the master copies of the specs.

## Why

- One place to see exactly how the laptop is meant to be, and why.
- Every change is dated, reviewable and reversible.
- Audit and Apply reports can be traced to the commit they applied.

## Consequences

- The laptop is changed only by committing here and running Apply.
- Secrets are never committed; they stay in the password manager.
- Edits to the specs happen in this repo, not in earlier drafts elsewhere.
