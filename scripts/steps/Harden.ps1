<#
.SYNOPSIS
    Step Harden: the hardening settings in config/hardening/settings.json (scope: decision
    0010, an always-on laptop at home used remotely).

.DESCRIPTION
    Lists every setting as [ok] or [change] (with the current and wanted value); -Apply sets
    the ones that differ. Uses Invoke-RbSettingsFile, the same loop as step Desktop.
    Save the check's output before -Apply: its [change] lines are the old values, the only
    record for undoing a setting (decision 0007). Restart Windows afterwards.

    Settings (IDs): HRD-P platform, HRD-T telemetry and AI, HRD-N network,
                    HRD-A attack surface reduction rules (block; ransomware rule in audit), HRD-L logging,
                    HRD-S services disabled (decisions 0009, 0024; a test keeps SSH, Tailscale,
                    WSL and networking services off that list).
    Also:   RustDesk's inbound firewall rules allow only Tailscale addresses (decision
            0010); its installer makes them open to every address, and updates may again.
    Config: config/hardening/settings.json
    Needs:  administrator
    Spec:   docs/specs/hardening-spec.md ("What -Step Harden sets now")
    Runbook: docs/runbooks/hardening.md

    Run it last in the rebuild: it changes UAC, locking and remote access, so the other
    steps and SSH are set up and tested first, then checked again after the restart.
    Disabled services keep running until that restart; to undo one, see decision 0009.

    Lessons (2026-12-13):
      - Save the check before every -Apply (dated file, docs/runbooks/hardening.md): it was
        overwritten once and had to be rebuilt from a session log.
      - RustDesk's installer opens its firewall rule to every address, and updates may again.
      - The lid on AC power defaulted to sleep, which takes the laptop off the tailnet
        (HRD-P12, HRD-P13). PUA protection defaulted to audit (HRD-P14 blocks).
      - ASR: 8 rules block; the ransomware rule (HRD-A10) audits first, because it can block
        new unsigned programs such as the vista-forge toolkit.

.EXAMPLE
    .\scripts\Invoke-Rebuild.ps1 -Step Harden > "$HOME\Desktop\harden-before-$(Get-Date -Format yyyyMMdd).txt"
    .\scripts\Invoke-Rebuild.ps1 -Step Harden -Apply
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
if ($Apply) { Assert-RbAdmin }

Write-Output 'Hardening settings (config/hardening/settings.json):'
Invoke-RbSettingsFile -Path (Get-RbConfigPath 'hardening\settings.json') -Apply:$Apply

# RustDesk's installer adds an inbound rule for RustDesk.exe open to every address (and
# re-adds it on update); narrow every such rule to the tailnet (decision 0010).
Write-Output 'RustDesk firewall:'
$rdExe = Join-Path $env:ProgramFiles 'RustDesk\RustDesk.exe'
$rdRules = @(Get-NetFirewallApplicationFilter -Program $rdExe -ErrorAction SilentlyContinue | Get-NetFirewallRule | Where-Object { $_.Direction -eq 'Inbound' })
if ($rdRules.Count -eq 0) { Write-RbItem 'ok' 'no inbound rule for RustDesk.exe' }
foreach ($r in $rdRules) {
    if (Test-RbTailnet ($r | Get-NetFirewallAddressFilter).RemoteAddress) { Write-RbItem 'ok' "$($r.DisplayName): from the tailnet only"; continue }
    Write-RbItem 'change' "$($r.DisplayName): from the tailnet only"
    if ($Apply) { $r | Set-NetFirewallRule -RemoteAddress $RbTailnet }
}

if ($Apply) { Write-Output 'Restart Windows to finish (services, UAC and policies take effect after a restart).' }
