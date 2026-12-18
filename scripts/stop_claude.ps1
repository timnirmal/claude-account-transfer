# Fully stops Claude Desktop, including the copy that keeps running in the tray after you close its window.
# Use it when save/restore says it is waiting for Claude Desktop to close, or before restoring chats into a window.
#   -Target normal     the normal Claude Desktop window (this also ends any Claude Code chat running in it)
#   -Target account2   a second window (any profile name from second-account\open_second_claude.bat)
#   -Target all        every Claude Desktop window
#   -Yes               do not ask first
# Anything unsaved in a stopped window is lost.
param([string]$Target = 'all', [switch]$Yes)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'ClaudeAccounts.ps1')

if ($Target -eq 'all') { $what = 'every Claude Desktop window'; $found = @(Get-DesktopProcesses -All) }
elseif ($Target -eq 'normal') { $what = 'the normal Claude Desktop window'; $found = @(Get-DesktopProcesses) }
else { [void](Get-AppFolder $Target); $what = "the second window '$Target'"; $found = @(Get-DesktopProcesses $Target) }

if ($found.Count -eq 0) { Write-Host "Nothing to stop: $what is not running."; exit 0 }
Write-Host "Found $($found.Count) Claude Desktop processes for $what."
if ($Target -eq 'normal' -or $Target -eq 'all') {
    Write-Host 'This also ends any Claude Code chat that is running inside the normal window.'
}
if (-not $Yes) {
    $answer = Read-Host "Stop them now? Anything unsaved in that window is lost. [y/N]"
    # Only an explicit yes counts. No answer at all (for example when there is no keyboard input) means no.
    $text = "$answer"
    $confirmed = ($text.Trim() -match '^(y|yes)$')
    if (-not $confirmed) { Write-Host 'Nothing was stopped.'; exit 0 }
}
foreach ($process in $found) { Stop-Process -Id $process.ProcessId -Force -ErrorAction SilentlyContinue }
Start-Sleep -Seconds 3
$left = if ($Target -eq 'all') { @(Get-DesktopProcesses -All) } elseif ($Target -eq 'normal') { @(Get-DesktopProcesses) } else { @(Get-DesktopProcesses $Target) }
if ($left.Count -eq 0) { Write-Host "Stopped $what." } else { Write-Host "$($left.Count) processes are still running. Run this again, or quit from the tray icon."; exit 1 }
