# 0007: Hardening is a rebuild step driven by a registry settings file

Date: 2026-12-13
Status: accepted (revises the script design in the hardening spec)

## Decision

Hardening is `Invoke-Rebuild.ps1 -Step Harden`, reading `config/hardening/settings.json` with the same loop as the Desktop step. Every setting is a registry value, mostly Group Policy keys. The first version sets the hardening spec's week-1 rollout: modules 1, 2 and 5, firewall logging for the learning phase, and attack surface reduction rules in audit mode. Firewall enforcement, App Control for Business, BitLocker with a PIN and a standard daily account come later, each as its own change.

## Why

- One loop already checks, applies and reports registry settings (Desktop step); reusing it adds a config file, not a new tool (CLAUDE.md, keep it simple).
- Policy keys written directly need no LGPO tool, and Windows Update doesn't reset them.
- The spec's separate entry script with Audit, Apply, Report and Rollback modes, restore points and signing was more machinery than one laptop needs: the step's output shows old values, and git shows every change.

## Consequences

- Rolling back a setting is by hand, from the old value the check printed before `-Apply`.
- When app control is enforced, the script must be signed or allowed by hash; decide then.
- Settings Windows refuses to take from a script (as with the widgets policy) are reported as `[failed]` and move to a by-hand step.
