#Requires -Version 5.1
<#
.SYNOPSIS
    Read-only inventory of the Windows laptop. See docs/specs/inventory-module.md.

.DESCRIPTION
    Capture   Collects installed apps and system state into config/inventory/<Label>/
              and writes a summary to reports/inventory-<Label>.md. Run as administrator.
    Diff      Compares two captures (default: newest vs the newest committed one before it)
              and writes reports/diff-<From>-to-<To>.md.
    Classify  Lists apps without a keep/remove/investigate decision and writes proposed
              entries to reports/apps-decisions-proposed-<Label>.json.

    Nothing on the system is changed. Logs go to %ProgramData%\win-laptop\logs.

.EXAMPLE
    .\scripts\Invoke-Inventory.ps1 -Mode Capture -Label baseline-0 -UserName rafael

.EXAMPLE
    .\scripts\Invoke-Inventory.ps1 -Mode Diff

.EXAMPLE
    .\scripts\Invoke-Inventory.ps1 -Mode Classify -Label baseline-0
#>
[CmdletBinding()]
param(
    [ValidateSet('Capture', 'Diff', 'Classify')]
    [string]$Mode = 'Capture',

    # Account whose per-user apps, extensions and settings are read. Defaults to the signed-in user.
    [string]$UserName = $env:USERNAME,

    # Capture folder name. Defaults to today's date (yyyy-MM-dd). Use baseline-0 for the first capture.
    [string]$Label,

    # Diff only: capture labels to compare.
    [string]$From,
    [string]$To,

    [string]$WslDistro = 'Ubuntu-24.04',
    [switch]$SkipWsl,
    [switch]$IncludeFonts,

    # Replace an existing capture folder with the same label (never allowed for baseline-0).
    [switch]$Force,

    # Run Capture without administrator rights (some categories will fail).
    [switch]$AllowNonAdmin,

    [string]$RepoRoot = (Split-Path -Parent $PSScriptRoot)
)

$ErrorActionPreference = 'Stop'

$onWindows = ($PSVersionTable.PSEdition -eq 'Desktop') -or ((Test-Path variable:IsWindows) -and $IsWindows)
if (-not $onWindows) { throw 'This script runs on Windows only.' }

Import-Module (Join-Path $PSScriptRoot 'modules\Inventory.psm1') -Force

$logDir = Join-Path $env:ProgramData 'win-laptop\logs'
$transcriptStarted = $false
try {
    if (-not (Test-Path -LiteralPath $logDir)) { New-Item -ItemType Directory -Path $logDir -Force | Out-Null }
    $logPath = Join-Path $logDir ('inventory-{0}-{1}.log' -f $Mode.ToLowerInvariant(), (Get-Date -Format 'yyyyMMdd-HHmmss'))
    Start-Transcript -Path $logPath | Out-Null
    $transcriptStarted = $true
}
catch { Write-Warning "Could not start a log transcript: $($_.Exception.Message)" }

try {
    Write-Information ("Inventory {0}, mode {1}, repo {2}" -f (Get-InvVersion), $Mode, $RepoRoot) -InformationAction Continue

    switch ($Mode) {
        'Capture' {
            if (-not (Test-InvAdmin) -and -not $AllowNonAdmin) {
                throw 'Capture needs an elevated (Run as administrator) session. Use -AllowNonAdmin to run anyway with reduced results.'
            }
            if (-not $Label) { $Label = Get-Date -Format 'yyyy-MM-dd' }
            $result = Invoke-InvCapture -RepoRoot $RepoRoot -Label $Label -UserName $UserName -WslDistro $WslDistro `
                -SkipWsl:$SkipWsl -IncludeFonts:$IncludeFonts -Force:$Force
            $problems = @($result.Manifest.Categories | Where-Object { $_.Status -ne 'ok' })
            Write-Information "Capture written to $($result.OutputDir)" -InformationAction Continue
            Write-Information "Summary: $($result.Summary)" -InformationAction Continue
            foreach ($p in $problems) {
                Write-Warning ("{0}: {1} - {2}" -f $p.Name, $p.Status, $p.Reason)
            }
            $result
        }
        'Diff' {
            $result = Invoke-InvDiff -RepoRoot $RepoRoot -From $From -To $To
            $total = 0
            foreach ($k in @($result.Changes.Keys)) { $total += @($result.Changes[$k]).Count }
            Write-Information ("Compared {0} to {1}: {2} changes. Report: {3}" -f $result.From, $result.To, $total, $result.Report) -InformationAction Continue
            $result
        }
        'Classify' {
            $result = Invoke-InvClassify -RepoRoot $RepoRoot -Label $Label
            Write-Information ("{0}: {1} apps need a decision, {2} decisions refer to apps no longer installed. Report: {3}" -f `
                $result.Label, $result.Unclassified, $result.Stale, $result.Report) -InformationAction Continue
            $result
        }
    }
}
finally {
    if ($transcriptStarted) { Stop-Transcript | Out-Null }
}
