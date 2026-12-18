# Saves the signed-in Claude Desktop account's chat list (archived chats left out) and its project/session tree.
# Writes exports\session-manifest.json (read by restore_chats.ps1) and exports\session-tree.txt (for reading), plus a
# dated copy of both under exports\session-snapshots\. Run it before you switch accounts.
# With -Profile <name> it reads a second Claude Desktop window (see second-account\) instead of the normal one.
param([string]$Root, [string]$Account, [string]$Profile)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'ClaudeAccounts.ps1')

# Projects are labelled with their folder name. To label one differently, add its full path, e.g.
# $ProjectNames = @{ 'C:\work\app' = 'app (monorepo)' }
$ProjectNames = @{}

function Get-Project($Data) {
    $cwd = Get-Field $Data 'originCwd'
    if (-not $cwd) { $cwd = Get-Field $Data 'cwd' }
    if (-not $cwd) { return 'No folder' }
    $cwd = $cwd -replace '[\\/]\.claude[\\/]worktrees[\\/].*$', ''   # a worktree belongs to its main folder
    if ($cwd -like '*scratch-workspaces*') { return 'No folder' }
    if ($ProjectNames.ContainsKey($cwd)) { return $ProjectNames[$cwd] }
    $leaf = Split-Path $cwd -Leaf
    if ($leaf) { return $leaf }
    return $cwd
}

if (-not $Root) { $Root = Get-SessionsRoot $Profile }
if (-not $Account) { $Account = Get-SignedInAccount $Profile }
if (-not $Account) {
    Write-Host 'Could not tell which account is signed in. Pass -Account <uuid>.'
    if ($Profile) { Write-Host "Open the '$Profile' window, sign in, open the Code tab and start a chat, then try again." }
    exit 1
}
if (-not (Test-Path $Root)) {
    Write-Host "No chat folder at $Root yet."
    if ($Profile) { Write-Host "Open the '$Profile' window, sign in, open the Code tab and start a chat, then try again." }
    exit 1
}

$deleted = Get-DeletedIds $Root
$best = @{}
$archivedIds = @{}
foreach ($entry in (Read-Entries $Root)) {
    if ($entry.Account -ne $Account -or $deleted.Contains((Get-Alias $entry))) { continue }
    if (Get-Field $entry.Data 'isArchived') { $archivedIds[$entry.Data['cliSessionId']] = $true; continue }
    $key = $entry.Data['cliSessionId']
    if (-not $best.ContainsKey($key) -or (Get-Activity $entry.Data) -gt (Get-Activity $best[$key].Data)) { $best[$key] = $entry }
}
$localToCli = @{}
foreach ($entry in $best.Values) { $localToCli[($entry.Name -replace '\.json$', '')] = $entry.Data['cliSessionId'] }

$chats = @()
foreach ($entry in $best.Values) {
    $spawned = Get-Field $entry.Data 'spawnedFrom'
    $parent = $null
    if ($spawned -is [RawJson]) {
        $from = $script:Json.DeserializeObject($spawned.Text)
        if ($from -is [System.Collections.IDictionary] -and $from.ContainsKey('sessionId')) { $parent = $localToCli[[string]$from['sessionId']] }
    }
    $title = Get-Field $entry.Data 'title'
    if (-not $title) { $title = '(untitled)' }
    $chats += [ordered]@{ cliSessionId = $entry.Data['cliSessionId']; title = [string]$title; project = (Get-Project $entry.Data)
                          parent = $parent; lastActivityAt = [long](Get-Activity $entry.Data) }
}
if ($chats.Count -eq 0) { Write-Host 'No chats found for that account.'; exit 1 }

# Readable tree: projects (No folder last), newest chats first, each chat under the chat it was spawned from.
$byId = @{}
foreach ($chat in $chats) { $byId[$chat.cliSessionId] = $chat }
$children = @{}
$roots = @{}
foreach ($chat in ($chats | Sort-Object { $_.lastActivityAt } -Descending)) {
    $parentChat = if ($chat.parent) { $byId[$chat.parent] } else { $null }
    if ($parentChat -and $parentChat.project -eq $chat.project) {
        if (-not $children.ContainsKey($parentChat.cliSessionId)) { $children[$parentChat.cliSessionId] = New-Object System.Collections.Generic.List[object] }
        $children[$parentChat.cliSessionId].Add($chat)
    } else {
        if (-not $roots.ContainsKey($chat.project)) { $roots[$chat.project] = New-Object System.Collections.Generic.List[object] }
        $roots[$chat.project].Add($chat)
    }
}
$lines = New-Object System.Collections.Generic.List[string]
$lines.Add("Claude Desktop chats - saved $(Get-Date -Format 'yyyy-MM-dd HH:mm')")
$lines.Add("Account: $Account")
$lines.Add("$($chats.Count) chats ($($archivedIds.Count) archived chats are not listed)")
$lines.Add('')
function Add-Branch($Chat, [int]$Depth) {
    $lines.Add(('    ' * $Depth) + '- ' + $Chat.title)
    if ($children.ContainsKey($Chat.cliSessionId)) { foreach ($child in $children[$Chat.cliSessionId]) { Add-Branch $child ($Depth + 1) } }
}
$projects = $roots.Keys | Sort-Object @{ Expression = { $_ -eq 'No folder' } }, @{ Expression = { $_.ToLower() } }
foreach ($project in $projects) {
    $count = @($chats | Where-Object { $_.project -eq $project }).Count
    $lines.Add("$project  ($count)")
    foreach ($chat in $roots[$project]) { Add-Branch $chat 1 }
    $lines.Add('')
}

# Chats archived here and not active in any other copy in this account: the restore can offer to archive them elsewhere too.
$archived = @($archivedIds.Keys | Where-Object { -not $best.ContainsKey($_) } | Sort-Object)
$manifest = [ordered]@{ savedAt = (Get-Date -Format 'yyyy-MM-ddTHH:mm:ss'); account = $Account; chats = @($chats); archived = $archived }
$manifestText = $manifest | ConvertTo-Json -Depth 5
$treeText = $lines -join "`r`n"
$out = Join-Path $script:RepoRoot 'exports'
$snapshot = Join-Path $out ('session-snapshots\' + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force $snapshot | Out-Null
foreach ($folder in @($out, $snapshot)) {
    [System.IO.File]::WriteAllText((Join-Path $folder 'session-manifest.json'), $manifestText, $script:Utf8NoBom)
    [System.IO.File]::WriteAllText((Join-Path $folder 'session-tree.txt'), $treeText, $script:Utf8NoBom)
}
Write-Host "Saved $($chats.Count) chats."
Write-Host "  $(Join-Path $out 'session-tree.txt')"
Write-Host "  $(Join-Path $out 'session-manifest.json')"
Write-Host "  dated copy: $snapshot"
