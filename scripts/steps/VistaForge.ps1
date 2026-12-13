<#
.SYNOPSIS
    Step VistaForge: the vista-forge toolkit on Windows (m and v commands, VS Code extensions).

.DESCRIPTION
    Shows which toolkit versions are installed under %LOCALAPPDATA%\vista-forge-toolkit.
    -Apply downloads and runs the toolkit's own install-windows.ps1, which checks the
    release's SHA256SUMS, puts m and v on the user Path and installs the VS Code extensions;
    it installs the newest release if that isn't installed yet.

    Config: none (the toolkit's installer decides)
    Needs:  your own account; no administrator (the toolkit installs per user)
    Spec:   docs/specs/rebuild-module.md, docs/specs/dev-environment-spec.md (Phase 5)
    Runbook: docs/runbooks/wsl-vista.md

    Open a new window afterwards: the Path change applies to new windows only.

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step VistaForge
    .\scripts\Invoke-Rebuild.ps1 -Step VistaForge -Apply
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
$toolkitRaw = 'https://raw.githubusercontent.com/vista-forge/toolkit-releases/main'

$dir = Join-Path $env:LOCALAPPDATA 'vista-forge-toolkit'
$installed = @(Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue | Where-Object Name -match '^\d' | ForEach-Object Name)
if ($installed.Count) { Write-RbItem 'ok' "installed: $($installed -join ', ') (-Apply installs the newest release if it isn't)" }
else { Write-RbItem 'install' 'newest release, with the toolkit''s install-windows.ps1' }

if (-not $Apply) { return }

$tmp = Join-Path $env:TEMP 'install-windows.ps1'
Invoke-WebRequest -UseBasicParsing -Uri "$toolkitRaw/install-windows.ps1" -OutFile $tmp
try { & $tmp } finally { Remove-Item -LiteralPath $tmp -Force }
