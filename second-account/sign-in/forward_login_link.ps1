# Hands a claude:// sign-in link to a second Claude Desktop window. Windows runs this (hidden) while redirect_login.ps1
# has the claude:// link handler pointed at it. The link is never shown or saved; only a one-line note is logged.
param([string]$Name, [string]$Link, [switch]$DryRun)
$ErrorActionPreference = 'Stop'
$log = Join-Path $env:TEMP 'claude-login-forward.log'
function Note([string]$Text) { Add-Content -Path $log -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) }
try {
    . (Join-Path $PSScriptRoot '..\scripts\AppLauncher.ps1')
    . (Join-Path $PSScriptRoot '..\..\scripts\ClaudeAccounts.ps1')
    $profileDir = Get-AppFolder $Name      # also checks the name
    if ("$Link" -notmatch '^claude://[^\s"]{1,4000}$') { Note "refused a link that does not look like claude:// (for '$Name')"; exit 1 }
    if ($DryRun) { Note "dry run: a claude:// link reached the forwarder for '$Name' (nothing was sent)"; Write-Host "Dry run. Would send a claude:// link to the '$Name' window ($profileDir)."; exit 0 }
    Start-ClaudeWithArguments "--user-data-dir=`"$profileDir`" -- `"$Link`""
    Note "sent a sign-in link to the '$Name' window"
} catch {
    Note "failed for '$Name': $($_.Exception.Message)"
    exit 1
}
