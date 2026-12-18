# Deletes many chats from ONE Claude Desktop window's account, the way Claude Desktop's own delete does: the chat's
# index file is removed and a small deleted_<id> marker is left. Only that window's account is touched; other accounts and
# windows keep their own copies. Every removed file is backed up first, and -Undo puts a run back.
#
#   delete_chats.ps1 -Profile work -Folder C:\code\my-project -Keep 'Title one|Title two'      preview
#   ... add -Apply to do it (quit that Claude Desktop window first; it waits)
#   -Folder <path>   chats whose project folder is this one (git worktrees count as their main folder)
#   -Title <text>    chats whose title contains this text (can be combined with -Folder)
#   -Keep <titles>   exact titles to keep, separated by |
#   -IncludeArchived also delete chats that are already archived (skipped by default)
#   -Yes             do not ask for the final confirmation
#   -Undo <backup folder>   put a previous run back (copies the files back and removes the markers)
#   -SyncDeletionsFrom <profile>   carry over deletions: delete here the chats that were deleted in that other window's account
#                    (matched by chat id). A chat is NOT deleted if it was used here after it was deleted there.
#                    (-SourceRoot / -SourceAccount point at a specific folder / account instead, e.g. for tests.)
# You must give -Folder and/or -Title (or -SyncDeletionsFrom), so it can never delete "everything" by accident.
param([string]$Profile, [string]$Account, [string]$Root, [string]$Folder, [string]$Title, [string]$Keep, [string]$Undo,
      [string]$SyncDeletionsFrom, [string]$SourceRoot, [string]$SourceAccount,
      [switch]$Apply, [switch]$Yes, [switch]$IncludeArchived)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'ClaudeAccounts.ps1')

$customRoot = [bool]$Root
if (-not $Root) { $Root = Get-SessionsRoot $Profile }
$windowName = if ($Profile) { "second window '$Profile'" } else { 'the normal Claude Desktop window' }

function Wait-ForWindowToClose {
    if (-not $customRoot -and (Test-DesktopRunning $Profile)) {
        Write-Host "`nClaude Desktop ($windowName) is running. Quit it fully (also from the system tray); this continues when it closes..."
        $stopFile = if ($Profile) { "second-account\stop_second_window.bat $Profile" } else { 'stop_normal_window.bat' }
        Write-Host "Closing the window with the X is not enough. Quit from the tray icon, or run $stopFile in another window."
        while (Test-DesktopRunning $Profile) { Start-Sleep -Seconds 2 }
        Start-Sleep -Seconds 2
    }
}

if ($Undo) {
    $manifestPath = Join-Path $Undo 'delete-manifest.json'
    if (-not (Test-Path $manifestPath)) { Write-Host "No delete-manifest.json in $Undo."; exit 1 }
    $items = @((Read-JsonFile $manifestPath)['items'])
    Write-Host "Undo: $($items.Count) chats from that run would be put back."
    if (-not $Apply) { Write-Host 'Preview only. Add -Apply to put them back.'; exit 0 }
    Wait-ForWindowToClose
    $back = 0
    foreach ($item in $items) {
        $source = Join-Path $Undo $item['backup']
        if ((Test-Path $source) -and -not (Test-Path $item['path'])) { Copy-Item $source $item['path']; $back++ }
        if (Test-Path $item['marker']) { Remove-Item $item['marker'] -Force }
    }
    Write-Host "Put back $back chats and removed their deletion markers."
    exit 0
}

$syncMode = [bool]($SyncDeletionsFrom -or $SourceRoot)
if (-not $Folder -and -not $Title -and -not $syncMode) { Write-Host 'Give -Folder and/or -Title (or -SyncDeletionsFrom) so it is clear which chats to delete.'; exit 1 }
if (-not $Account) { $Account = Get-SignedInAccount $Profile }
if (-not $Account) { Write-Host 'Could not tell which account is signed in. Pass -Account <uuid>.'; exit 1 }
if (-not (Test-Path $Root)) { Write-Host "No chat folder at $Root yet."; exit 1 }

function Get-ProjectFolder($Data) {
    $cwd = Get-Field $Data 'originCwd'
    if (-not $cwd) { $cwd = Get-Field $Data 'cwd' }
    if (-not $cwd) { return '' }
    return (($cwd -replace '[\\/]\.claude[\\/]worktrees[\\/].*$', '') -replace '/', '\').TrimEnd('\')
}
$keepTitles = @($Keep -split '\|' | Where-Object { $_ } | ForEach-Object { $_.Trim().ToLowerInvariant() })
$folderWanted = if ($Folder) { ($Folder -replace '/', '\').TrimEnd('\') } else { $null }

$entries = Read-Entries $Root
$deleted = Get-DeletedIds $Root
$mine = @($entries | Where-Object { $_.Account -eq $Account -and -not $deleted.Contains((Get-Alias $_)) })
$usedSince = @()
$sourceMarkerCount = 0
if ($syncMode) {
    # Carry over deletions: markers in the other account's folder name the chats that were deleted there; a marker holds
    # the time of the deletion (milliseconds). Chats are matched by their id (the file name), which copies keep.
    if (-not $SourceRoot) { $SourceRoot = Get-SessionsRoot $SyncDeletionsFrom }
    if (-not $SourceAccount) { $SourceAccount = Get-SignedInAccount $SyncDeletionsFrom }
    if (-not $SourceAccount -or -not (Test-Path $SourceRoot)) { Write-Host 'Could not find the source window''s chat folder or account.'; exit 1 }
    $deletedThere = @{}
    foreach ($marker in (Get-ChildItem (Join-Path (Join-Path $SourceRoot $SourceAccount) '*\deleted_*') -File -ErrorAction SilentlyContinue)) {
        $when = [long]0
        [void][long]::TryParse(([System.IO.File]::ReadAllText($marker.FullName)).Trim(), [ref]$when)
        $deletedThere[$marker.Name.Substring('deleted_'.Length)] = $when
    }
    $sourceMarkerCount = $deletedThere.Count
    $matching = @($mine | Where-Object { $deletedThere.ContainsKey((Get-Alias $_)) })
    $usedSince = @($matching | Where-Object { $deletedThere[(Get-Alias $_)] -gt 0 -and (Get-Activity $_.Data) -gt $deletedThere[(Get-Alias $_)] })
    $matching = @($matching | Where-Object { $usedSince -notcontains $_ })
    $IncludeArchived = $true      # a deletion elsewhere also applies to a chat that is archived here
} else {
    $matching = @($mine | Where-Object {
        (-not $folderWanted -or (Get-ProjectFolder $_.Data) -ieq $folderWanted) -and
        (-not $Title -or ([string](Get-Field $_.Data 'title')).IndexOf($Title, [StringComparison]::OrdinalIgnoreCase) -ge 0) })
}
$kept = @($matching | Where-Object { $keepTitles -contains ([string](Get-Field $_.Data 'title')).Trim().ToLowerInvariant() })
$candidates = @($matching | Where-Object { $keepTitles -notcontains ([string](Get-Field $_.Data 'title')).Trim().ToLowerInvariant() })
$archivedSkipped = @($candidates | Where-Object { (Get-Field $_.Data 'isArchived') -and -not $IncludeArchived })
$doomed = @($candidates | Where-Object { $IncludeArchived -or -not (Get-Field $_.Data 'isArchived') })

Write-Host "Account $($Account.Substring(0, 8)) in ${windowName}: $($mine.Count) chats."
if ($syncMode) {
    Write-Host "$sourceMarkerCount chats were deleted in the source account ($($SourceAccount.Substring(0, 8)))."
    Write-Host "  still present here: $($matching.Count + $usedSince.Count);  skipped because they were used here AFTER that deletion: $($usedSince.Count)"
    foreach ($entry in ($usedSince | Select-Object -First 8)) { Write-Host "    left alone (used since): $(Get-Field $entry.Data 'title')" }
    Write-Host "$($kept.Count) kept by -Keep, $($doomed.Count) would be deleted."
} else {
    Write-Host "$($matching.Count) match your filter: $($kept.Count) kept by -Keep, $($doomed.Count) would be deleted$(if ($archivedSkipped.Count) { ", $($archivedSkipped.Count) archived ones skipped (add -IncludeArchived)" })."
}
foreach ($entry in $kept) { Write-Host "  KEEP    $(Get-Field $entry.Data 'title')" }
foreach ($entry in ($doomed | Sort-Object { Get-Activity $_.Data } -Descending | Select-Object -First 15)) { Write-Host "  delete  $(Get-Field $entry.Data 'title')" }
if ($doomed.Count -gt 15) { Write-Host "  ... and $($doomed.Count - 15) more" }
if ($keepTitles.Count -gt $kept.Count) {
    $found = @($kept | ForEach-Object { ([string](Get-Field $_.Data 'title')).Trim().ToLowerInvariant() })
    foreach ($t in ($keepTitles | Where-Object { $found -notcontains $_ })) { Write-Host "  note: no chat titled '$t' matched your filter, so nothing was protected for it." }
}
if ($doomed.Count -eq 0) { exit 0 }
if (-not $Apply) { Write-Host "`nPreview only. Quit that Claude Desktop window, then run again with -Apply."; exit 0 }
if (-not $Yes) {
    $answer = Read-Host "`nType DELETE to remove these $($doomed.Count) chats from this account (a backup is made first)"
    if ("$answer".Trim() -cne 'DELETE') { Write-Host 'Nothing was deleted.'; exit 0 }
}
Wait-ForWindowToClose

$backup = New-BackupDir $script:RepoRoot
New-Item -ItemType Directory -Force $backup | Out-Null
$stamp = [string][DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
$items = @()
$done = 0
foreach ($entry in $doomed) {
    $alias = Get-Alias $entry
    $marker = Join-Path (Split-Path $entry.Path -Parent) ("deleted_" + $alias)
    $backupName = $entry.Account.Substring(0, 8) + '-' + $entry.Name
    try {
        for ($n = 2; Test-Path (Join-Path $backup $backupName); $n++) { $backupName = "$n-" + $entry.Account.Substring(0, 8) + '-' + $entry.Name }
        Copy-Item $entry.Path (Join-Path $backup $backupName)
        $items += @{ path = $entry.Path; marker = $marker; backup = $backupName; title = [string](Get-Field $entry.Data 'title') }
        [System.IO.File]::WriteAllText((Join-Path $backup 'delete-manifest.json'), ([ordered]@{ account = $Account; items = $items } | ConvertTo-Json -Depth 4), $script:Utf8NoBom)
        Remove-Item $entry.Path -Force
        if (-not (Test-Path $marker)) { [System.IO.File]::WriteAllText($marker, $stamp) }
        $done++
    } catch { Write-Host "  skipped: $(Get-Field $entry.Data 'title') - $($_.Exception.Message)" }
}
Write-Host "`nDeleted $done chats. Backup (and what -Undo needs): $backup"
Write-Host "To put them back:  delete_chats.ps1 $(if ($Profile) { "-Profile $Profile " })-Undo `"$backup`" -Apply"
