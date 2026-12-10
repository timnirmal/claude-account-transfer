# Adds the chats saved by save_sessions.ps1 to the Claude Desktop account that is signed in now.
# With no switches this only previews. Add -Apply to write. Chats the account already lists are left alone and chats
# you deleted are never brought back. Quit Claude Desktop before applying.
#
# -Profile <name>  restore into a second Claude Desktop window (see second-account\) instead of the normal one.
#                  Chats can come from either window's folder.
# -To <uuid>       target account (default: the account that window is signed in to)
# -Root <folder>   use one specific claude-code-sessions folder only; -AlsoRoot <folders> adds more places to copy from
param([switch]$Apply, [string]$Profile, [string]$To, [string]$Root, [string[]]$AlsoRoot, [string]$Manifest)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'ClaudeAccounts.ps1')

$customRoot = [bool]$Root
if (-not $Root) { $Root = Get-SessionsRoot $Profile }
if (-not $Manifest) { $Manifest = Join-Path $PSScriptRoot 'exports\session-manifest.json' }
if (-not (Test-Path $Manifest)) { Write-Host "No saved chat list at $Manifest. Run save_sessions first."; exit 1 }
$saved = Read-JsonFile $Manifest
$chats = @($saved['chats'])
$target = $To
if (-not $target) { $target = Get-SignedInAccount $Profile }
if (-not $target) {
    Write-Host 'Could not tell which account is signed in. Sign in to Claude Desktop, or pass -To <uuid>.'
    if ($Profile) { Write-Host "Open the '$Profile' window, sign in, open the Code tab and start a chat, then try again." }
    exit 1
}
$workspace = Get-HomeWorkspace $Root $target
if (-not $workspace) {
    Write-Host 'That account has no workspace folder yet. Open Claude Desktop, sign in, open the Code tab once, then try again.'
    exit 1
}

# Chat files can be copied from any window's folder on this computer (a custom -Root only looks where you point it).
$readRoots = @($Root) + @($AlsoRoot)
if (-not $customRoot) { $readRoots += Get-KnownRoots }
$readRoots = @($readRoots | Where-Object { $_ -and (Test-Path $_) } | Sort-Object { Get-FullRoot $_ } -Unique)
$entries = New-Object System.Collections.Generic.List[object]
$deleted = New-Object 'System.Collections.Generic.HashSet[string]'
foreach ($folder in $readRoots) {
    foreach ($entry in (Read-Entries $folder)) { $entries.Add($entry) }
    foreach ($id in (Get-DeletedIds $folder)) { [void]$deleted.Add($id) }
}
$index = New-ChatIndex $entries
$targetFull = Get-FullRoot $Root
$windowName = if ($Profile) { "second window '$Profile'" } else { 'the normal Claude Desktop window' }
Write-Host "Saved chat list: $($chats.Count) chats, saved $(Get-Field $saved 'savedAt')"
Write-Host "Restoring into $windowName."
Write-Host 'Accounts on this computer:'
foreach ($folder in $readRoots) {
    $full = Get-FullRoot $folder
    $label = if ($full -eq (Get-FullRoot (Get-SessionsRoot))) { 'normal window' } else { Split-Path (Split-Path $full -Parent) -Leaf }
    foreach ($account in (Get-AccountFolders $folder)) {
        $count = @($entries | Where-Object { $_.Root -eq $full -and $_.Account -eq $account.Name }).Count
        $notes = @()
        if ($full -eq $targetFull -and $account.Name -eq $target) { $notes += 'TARGET - chats will be added to this account' }
        if ($account.Name -eq (Get-Field $saved 'account')) { $notes += 'the chat list was saved from this account' }
        Write-Host ('  {0,-14} {1}  {2,4} chats  {3}' -f $label, $account.Name.Substring(0, 8), $count, ($notes -join '; '))
    }
}

$have = 0
$todo = @()
$problems = @()
foreach ($chat in $chats) {
    $plan = Get-ChatPlan $index $deleted $chat['cliSessionId'] $Root $target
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
    Write-Host 'Nothing to add. The target account already has every saved chat.'
    Write-Host 'To move chats into a different account, sign in to it in Claude Desktop, open its Code tab once,'
    Write-Host 'and run this again. The TARGET line above must show that account.'
    exit 0
}
foreach ($item in ($todo | Select-Object -First 15)) { Write-Host "    + $($item[0]['title'])" }
if ($todo.Count -gt 15) { Write-Host "    ... and $($todo.Count - 15) more" }
if (-not $Apply) {
    Write-Host ''
    Write-Host 'Preview only. Quit that Claude Desktop window, then run again with -Apply (or double-click restore_chats.bat).'
    exit 0
}
if (-not $customRoot -and (Test-DesktopRunning $Profile)) {
    Write-Host ''
    Write-Host "Claude Desktop ($windowName) is running. Quit it fully (also from the system tray); this continues when it closes..."
    Write-Host 'Closing the window with the X button is not enough: it keeps running in the tray. Quit it from the tray icon,'
    $stopFile = if ($Profile) { 'second-account\stop_second_window.bat' } else { 'stop_normal_window.bat' }
    Write-Host "or double-click $stopFile in another window to stop it."
    while (Test-DesktopRunning $Profile) { Start-Sleep -Seconds 2 }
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
