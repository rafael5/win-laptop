<#
.SYNOPSIS
    Action Upgrade (pc-upgrade): updates the apps and Defender's signatures.

.DESCRIPTION
    Unlike the health checks, this one changes the laptop, and only with -Apply (decision 0013).

    Without -Apply nothing changes: each line is [ok], or [change] with what -Apply would
    do. With -Apply:

      - apps:      winget upgrade --all (source winget), agreements accepted. Pinned apps
                   (PowerShell 7's .msi, decision 0019) are listed but skipped
      - Defender:  Update-MpSignature
    Not touched: the per-user apps (terminal tools, Claude Code): winget refuses them from an
    administrator window; run winget upgrade --all in a normal window. Windows Update (it installs on its own; pc-updates says what is waiting
    and whether a restart is due; decision 0023), Dell BIOS and drivers (step Firmware), Ubuntu's packages (in Ubuntu:
    sudo apt update && sudo apt full-upgrade), RustDesk (step Apps installs it from GitHub),
    the PWAsForFirefox runtime (firefoxpwa runtime install; docs/runbooks/updates.md).

    Afterwards run pc-drift: an update can put a setting back, as RustDesk's installer does
    with its firewall rule.

    Watch out: over SSH or RustDesk, an update of Tailscale drops the connection for a
    moment; the upgrade carries on and the laptop comes back by itself.

    Config:  none
    Needs:   nothing to look; administrator for -Apply
    Spec:    docs/specs/health-checks.md
    Runbook: docs/runbooks/updates.md

.EXAMPLE
    pc-upgrade            # see what would be updated
    pc-upgrade -Apply     # update (admin)
#>
#Requires -Version 5.1
[CmdletBinding()]
param([switch]$Apply)

$ErrorActionPreference = 'Stop'
Import-Module (Join-Path (Split-Path -Parent $PSScriptRoot) 'modules\Rebuild.psm1') -Force
if ($Apply -and -not (Test-RbAdmin)) { Write-Output 'Not run: pc-upgrade -Apply needs administrator. Run it with sudo in front: sudo pc-upgrade -Apply'; exit 1 }

# --- Check ------------------------------------------------------------------------------------
$w = Get-RbWingetUpgrades
if ($w.ExitCode -ne 0) { Write-RbItem 'failed' "Could not ask winget (exit code $($w.ExitCode))" }
elseif ($w.Rows.Count -eq 0) { Write-RbItem 'ok' 'Apps: winget has nothing to upgrade' }
foreach ($row in $w.Rows) { Write-RbItem 'change' "Apps: upgrade $row" }

$age = (Get-MpComputerStatus).AntivirusSignatureAge
if ($age -eq 0) { Write-RbItem 'ok' 'Defender signatures are from today' }
else { Write-RbItem 'change' "Defender signatures are $age days old: update them" }
Write-RbItem 'by hand' 'Windows Update: not done here; pc-updates lists what is waiting (decision 0023)'

if (-not $Apply) { return }

# --- Apply ------------------------------------------------------------------------------------
if ($w.Rows.Count) {
    $r = Invoke-RbNative 'winget' @('upgrade', '--all', '--source', 'winget', '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity') -Interactive
    if ($r.ExitCode -ne 0) { Write-Output "winget ended with exit code $($r.ExitCode): some apps may not have been upgraded; run pc-upgrade again to see which." }
}
if ($age -ne 0) { Update-MpSignature }
Write-Output 'Done. Now run pc-drift: an update can put a setting back.'
