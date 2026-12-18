# Signs in a second Claude Desktop window without the browser sending the sign-in to the main window.
#
# Sign-in ends with a claude:// link that Windows sends to the MAIN window. This points that one per-user Windows setting
# (HKCU\Software\Classes\claude, the program that opens claude:// links) at a small forwarder for the length of ONE
# sign-in, so the link reaches the window you name, then puts the original setting back.
#
#   1. Open the window:  open_second_claude.bat <name>     (do not start or restart the main window meanwhile)
#   2. Run:              redirect_login.bat <name>
#   3. In that window click sign in, and finish in the browser.
# It restores the setting by itself when that window is signed in, after 5 minutes, or when you press a key.
# If anything goes wrong (closed the window, power cut): run  restore_login_handler.bat
# (-Scheme, -NoWait, -SkipChecks and -DryRunForwarder exist for testing the logic on a throwaway link type.)
param([string]$Name = 'account2', [switch]$Restore, [string]$Scheme = 'claude', [switch]$NoWait, [switch]$SkipChecks, [switch]$DryRunForwarder)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'ClaudeAccounts.ps1')

if ($Scheme -notmatch '^[a-z][a-z0-9+.-]{0,30}$') { throw 'Invalid link type name.' }
$key = "HKCU:\Software\Classes\$Scheme\shell\open\command"
$backupDir = Join-Path $env:LOCALAPPDATA 'claude-account-transfer'
$backupFile = Join-Path $backupDir "handler-backup-$Scheme.txt"
$forwarder = Join-Path $PSScriptRoot 'forward_login_link.ps1'

function Get-Handler { if (Test-Path $key) { return [string](Get-ItemProperty $key).'(default)' } return $null }
function Set-Handler([string]$Command) {
    if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
    Set-ItemProperty -Path $key -Name '(default)' -Value $Command
}
function Restore-Handler {
    if (Test-Path $backupFile) {
        $original = [System.IO.File]::ReadAllText($backupFile).Trim()
        if ($original -eq '<no-scheme-key>') {          # nothing was registered before: remove what we created
            Remove-Item -Path "HKCU:\Software\Classes\$Scheme" -Recurse -Force -ErrorAction SilentlyContinue
        } elseif ($original -eq '<no-command>') {       # the link type existed but had no open command
            Remove-Item -Path "HKCU:\Software\Classes\$Scheme\shell" -Recurse -Force -ErrorAction SilentlyContinue
        } else {
            Set-Handler $original
        }
        Remove-Item $backupFile -Force
        Write-Host "The $Scheme`:// link handler is back to what it was."
    } else {
        $current = Get-Handler
        if ($current -and $current -like '*forward_login_link.ps1*') {
            # no backup (it was lost): rebuild the standard Claude Desktop setting
            $package = Get-AppxPackage -Name '*Claude*' | Select-Object -First 1
            if (-not $package) { throw 'No backup found and Claude Desktop is not a Store install; start the main Claude Desktop once and it will fix the setting.' }
            Set-Handler ('"' + (Join-Path $package.InstallLocation 'app\Claude.exe') + '" -- "%1"')
            Write-Host 'No backup was found, so the standard Claude Desktop setting was rebuilt.'
        } else {
            Write-Host 'Nothing to restore: the link handler is not redirected.'
        }
    }
}

if ($Restore) { Restore-Handler; exit 0 }

$profileDir = Get-AppFolder $Name      # also checks the name
if (-not (Test-Path $profileDir)) { Write-Host "There is no '$Name' window yet. Open it first with open_second_claude.bat $Name."; exit 1 }
if (-not $NoWait -and -not $SkipChecks -and -not (Test-DesktopRunning $Name)) {
    Write-Host "The '$Name' window is not open. Open it with open_second_claude.bat $Name first, then run this again."
    exit 1
}
$current = Get-Handler
New-Item -ItemType Directory -Force $backupDir | Out-Null
if ($current -and $current -like '*forward_login_link.ps1*') {
    Write-Host 'A redirect was already active (an earlier run was interrupted). Keeping the original setting saved then.'
} elseif ($current) {
    [System.IO.File]::WriteAllText($backupFile, $current)
} else {
    # Nothing is registered for this link type for the current Windows user ($env:USERNAME). Create it for this sign-in only.
    $hadScheme = Test-Path "HKCU:\Software\Classes\$Scheme"
    Write-Host "No '$Scheme' link handler was registered for Windows user '$env:USERNAME'; adding one just for this sign-in."
    [System.IO.File]::WriteAllText($backupFile, $(if ($hadScheme) { '<no-command>' } else { '<no-scheme-key>' }))
    if (-not $hadScheme) {
        New-Item -Path "HKCU:\Software\Classes\$Scheme" -Force | Out-Null
        Set-ItemProperty -Path "HKCU:\Software\Classes\$Scheme" -Name '(default)' -Value "URL:$Scheme"
        New-ItemProperty -Path "HKCU:\Software\Classes\$Scheme" -Name 'URL Protocol' -Value '' -PropertyType String -Force | Out-Null
    }
}
$accountAtStart = if ($NoWait) { $null } else { Get-SignedInAccount $Name }
$forwardCommand = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $forwarder + '" -Name "' + $Name + '" -Link "%1"' + $(if ($DryRunForwarder) { ' -DryRun' } else { '' })
Set-Handler $forwardCommand
Write-Host "Redirect is ON: claude:// links now go to the '$Name' window."
if ($NoWait) { Write-Host '(-NoWait: not waiting; run with -Restore to switch it back.)'; exit 0 }
$runLog = Join-Path $env:TEMP 'claude-login-redirect.log'
function Note([string]$Text) { Add-Content -Path $runLog -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) }
Note "redirect ON for '$Name' (link type '$Scheme')"
$reason = 'unknown'
try {
    Write-Host ''
    Write-Host "Now, in the '$Name' window: click sign in, and finish signing in in the browser."
    Write-Host 'This stops by itself once that window is signed in (or after 5 minutes). To stop early, press Q.'
    try { $Host.UI.RawUI.FlushInputBuffer() } catch { }     # ignore any key pressed while this window was opening
    $deadline = (Get-Date).AddMinutes(5)
    $reason = 'timed out after 5 minutes without a new sign-in'
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Seconds 2
        $account = Get-SignedInAccount $Name
        if ($account -and $account -ne $accountAtStart) {
            $reason = "signed in: account $($account.Substring(0, 8))"
            Write-Host "`nSigned in: the '$Name' window is now on account $($account.Substring(0, 8))."
            break
        }
        try {
            if ([Console]::KeyAvailable) {
                $key = [Console]::ReadKey($true)
                if ($key.KeyChar -eq 'q' -or $key.KeyChar -eq 'Q') { $reason = 'stopped by you (Q)'; Write-Host "`nStopped early."; break }
            }
        } catch { }
    }
    if ($reason -like 'timed out*') { Write-Host "`nTimed out after 5 minutes without a new sign-in." }
} finally {
    Restore-Handler
    Note "redirect OFF: $reason"
}
Write-Host "Log of this run: $runLog"
Write-Host "Log of what was forwarded (no links): $(Join-Path $env:TEMP 'claude-login-forward.log')"
