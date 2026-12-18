# Finishes signing in a second Claude Desktop window.
#
# Signing in opens your browser, which finishes with a claude:// link. Windows sends that link to the MAIN Claude Desktop
# window, not to the second window that started the sign-in, so the second window never logs in. This hands the link to
# the right window instead.
#
#   1. In the second window, click sign in. The browser opens and you sign in.
#   2. When the browser offers to open Claude, click Cancel (so the main window does not take the link).
#   3. Copy the claude:// link (right-click the "Open Claude" button or link, then "Copy link address").
#   4. Run this and paste the link. It is not shown on screen and is not saved anywhere.
#
# The link is a one-time sign-in code: treat it like a password, and use it within a minute or two.
param([string]$Name = 'account2', [switch]$DryRun)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot '..\scripts\AppLauncher.ps1')
. (Join-Path $PSScriptRoot '..\..\scripts\ClaudeAccounts.ps1')

$profileDir = Get-AppFolder $Name    # also checks the name
if (-not (Test-Path $profileDir)) {
    Write-Host "There is no '$Name' window yet. Open it first with open_second_claude.bat $Name, then click sign in there."
    exit 1
}
if (-not (Test-DesktopRunning $Name)) {
    Write-Host "The '$Name' window is not open. Open it with open_second_claude.bat $Name, click sign in there, and finish the"
    Write-Host 'sign-in in the browser first. A link from a different sign-in attempt will not work.'
    exit 1
}

# CLAUDE_LOGIN_LINK exists only so the helper can be tested without a keyboard.
$link = $env:CLAUDE_LOGIN_LINK
if (-not $link) {
    $secure = Read-Host "Paste the claude:// link for the '$Name' window (it will not be shown), then press Enter" -AsSecureString
    $bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
    try { $link = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) } finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }
}
$link = "$link".Trim()
if ($link -notmatch '^claude://[^\s"]{1,4000}$') {
    Write-Host 'That is not a claude:// link (it must start with claude:// and have no spaces or quote marks). Nothing was sent.'
    exit 1
}

$arguments = "--user-data-dir=`"$profileDir`" -- `"$link`""
if ($DryRun) {
    Write-Host "Dry run. Would start Claude Desktop with: --user-data-dir=`"$profileDir`" -- `"$($link.Substring(0, 12))...(link hidden)`""
    exit 0
}
Start-ClaudeWithArguments $arguments
$link = $null; $arguments = $null
Write-Host "Link sent to the '$Name' window. Waiting for it to sign in..."
for ($i = 0; $i -lt 20; $i++) {
    Start-Sleep -Seconds 2
    $account = Get-SignedInAccount $Name
    if ($account) { Write-Host "Signed in: the '$Name' window is now on account $($account.Substring(0, 8))."; exit 0 }
}
Write-Host "No sign-in detected yet. Look at the '$Name' window: if it still asks you to sign in, the link may have expired"
Write-Host 'or this version of Claude Desktop did not accept it. Start the sign-in again and try once more.'
exit 1
