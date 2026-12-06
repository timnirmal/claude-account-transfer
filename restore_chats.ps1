# Adds the chats saved by save_sessions.ps1 to the Claude Desktop account that is signed in now.
# With no switches this only previews. Add -Apply to write. Chats the account already lists are left alone and chats
# you deleted are never brought back. Quit Claude Desktop before applying.
param([switch]$Apply, [string]$To, [string]$Root, [string]$Manifest)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'ClaudeAccounts.ps1')

if (-not $Root) { $Root = Get-SessionsRoot }
if (-not $Manifest) { $Manifest = Join-Path $PSScriptRoot 'exports\session-manifest.json' }
if (-not (Test-Path $Manifest)) { Write-Host "No saved chat list at $Manifest. Run save_sessions first."; exit 1 }
$saved = Read-JsonFile $Manifest
$chats = @($saved['chats'])
$target = $To
if (-not $target) { $target = Get-SignedInAccount }
if (-not $target) { Write-Host 'Could not tell which account is signed in. Sign in to Claude Desktop, or pass -To <uuid>.'; exit 1 }
$workspace = Get-HomeWorkspace $Root $target
if (-not $workspace) {
    Write-Host 'That account has no workspace folder yet. Open Claude Desktop, sign in, open the Code tab once, then try again.'
    exit 1
}

$entries = Read-Entries $Root
$index = New-ChatIndex $entries
$deleted = Get-DeletedIds $Root
Write-Host "Saved chat list: $($chats.Count) chats, saved $(Get-Field $saved 'savedAt')"
Write-Host 'Accounts on this computer:'
foreach ($folder in (Get-AccountFolders $Root)) {
    $count = @($entries | Where-Object { $_.Account -eq $folder.Name }).Count
    $notes = @()
    if ($folder.Name -eq $target) { $notes += 'TARGET - chats will be added to this account' }
    if ($folder.Name -eq (Get-Field $saved 'account')) { $notes += 'the chat list was saved from this one' }
    Write-Host ('  {0}  {1,4} chats  {2}' -f $folder.Name.Substring(0, 8), $count, ($notes -join '; '))
}

$have = 0
$todo = @()
$problems = @()
foreach ($chat in $chats) {
    $plan = Get-ChatPlan $index $deleted $chat['cliSessionId'] $target
    switch ($plan.Action) {
        'have' { $have++ }
        'copy' { $todo += , @($chat, $plan.Entry) }
        default { $problems += , @($chat['title'], $plan.Detail) }
    }
}
Write-Host ''
Write-Host "  Already in the target account: $have"
Write-Host "  Missing, would be added:       $($todo.Count)"
Write-Host "  Cannot be added:               $($problems.Count)"
foreach ($problem in $problems) { Write-Host "    - $($problem[0]): $($problem[1])" }
if ($todo.Count -eq 0) {
    Write-Host ''
    Write-Host 'Nothing to add. The signed-in account already has every saved chat.'
    Write-Host 'To move chats into a different account, sign in to it in Claude Desktop, open its Code tab once,'
    Write-Host 'and run this again. The TARGET line above must show that account.'
    exit 0
}
foreach ($item in ($todo | Select-Object -First 15)) { Write-Host "    + $($item[0]['title'])" }
if ($todo.Count -gt 15) { Write-Host "    ... and $($todo.Count - 15) more" }
if (-not $Apply) {
    Write-Host ''
    Write-Host 'Preview only. Quit Claude Desktop, then run again with -Apply (or double-click restore_chats.bat).'
    exit 0
}
$usesRealFolder = (Join-Path $Root '.') -eq (Join-Path (Get-SessionsRoot) '.')
if ($usesRealFolder -and (Test-DesktopRunning)) {
    Write-Host ''
    Write-Host 'Claude Desktop is running. Quit it fully (also from the system tray); this continues when it closes...'
    while (Test-DesktopRunning) { Start-Sleep -Seconds 2 }
    Start-Sleep -Seconds 2
}
$backup = New-BackupDir $PSScriptRoot
$done = 0
foreach ($item in $todo) {
    try {
        [void](Copy-ChatInto $item[1] $Root $target $workspace $backup)
        $done++
        Write-Host "  added: $($item[0]['title'])"
    } catch {
        Write-Host "  skipped: $($item[0]['title']) - $($_.Exception.Message)"
    }
}
Write-Host ''
Write-Host "Added $done chats. Backup of the source files: $backup"
Write-Host 'Reopen Claude Desktop to see them.'
