<#
.SYNOPSIS
    Step Desktop: the desktop settings in config/desktop/settings.json (desktop module spec).

.DESCRIPTION
    Lists every setting as [ok] or [change] (with the current and wanted value); -Apply sets
    the ones that differ. Uses Invoke-RbSettingsFile, the same loop as step Harden.
    Sign out and back in afterwards to see every change.

    Config: config/desktop/settings.json (IDs DSK-xx)
    Needs:  your own account (the settings are per user, HKCU). Administrator only for HKLM entries.
    Spec:   docs/specs/desktop-module.md
    Runbook: docs/runbooks/desktop.md

    Not here, on purpose:
      - Widgets off: Windows refused the policy from a script (blocked by the User Choice
        Protection Driver), so it is a by-hand gpedit step in docs/runbooks/desktop.md.
      - StartAllBack, XMeters, folder toolbars, Terminal default profile: set by hand once.

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Desktop
    .\scripts\Invoke-Rebuild.ps1 -Step Desktop -Apply
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force

Write-Output 'Desktop settings (config/desktop/settings.json):'
Invoke-RbSettingsFile -Path (Get-RbConfigPath 'desktop\settings.json') -Apply:$Apply
if ($Apply) { Write-Output 'Sign out and back in to see every change.' }
