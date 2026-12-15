# PowerShell 7 profile. Copied by hand to $PROFILE (docs/runbooks/apps.md).

# y: open Yazi; on quit, stay in the folder it was in (q). Q quits without changing folder.
function y {
    $tmp = (New-TemporaryFile).FullName
    yazi $args --cwd-file="$tmp"
    $cwd = Get-Content -Path $tmp -Encoding UTF8
    if ($cwd -and $cwd -ne $PWD.Path) {
        Set-Location -LiteralPath (Resolve-Path -LiteralPath $cwd).Path
    }
    Remove-Item -Path $tmp
}
