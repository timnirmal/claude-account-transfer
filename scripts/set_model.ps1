# Changes the model (and optionally the effort level) stored for chats in Claude Desktop's Code tab.
# With no -Apply this only previews what would change. Quit that Claude Desktop window before using -Apply.
#
#   set_model.ps1 -Title Edge -Model claude-sonnet-5-5 -Limit 1       preview, then add -Apply to do it
#   -Title <text>       only chats whose title contains this text (not case sensitive); several: -Title 'a|b'
#   -FromModel <id>     only chats currently using this model
#   -Model <id>         the model to set;  -Effort <level>  the effort level to set (optional)
#   -Limit <n>          change at most n chats (use 1 to try it out first)
#   -IncludeArchived    also change archived chats (skipped by default)
#   -AllowNewModel      allow a model or effort that no chat on this computer uses yet
#   -Profile <name>     work on a second Claude Desktop window instead of the normal one
# This edits Claude Desktop's own files, which is not an official feature: try it on one chat first.
param([string[]]$Title, [string]$FromModel, [string]$Model, [string]$Effort, [int]$Limit = 0, [switch]$Apply,
      [switch]$IncludeArchived, [switch]$AllowNewModel, [string]$Profile, [string]$Account, [string]$Root)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
. (Join-Path $PSScriptRoot 'ClaudeAccounts.ps1')

# Several titles can be given as an array, or in one text separated by | (the way to do it from the command line).
$Title = @($Title | ForEach-Object { $_ -split '\|' } | Where-Object { $_ })
$customRoot = [bool]$Root
if (-not $Root) { $Root = Get-SessionsRoot $Profile }
if (-not $Account) { $Account = Get-SignedInAccount $Profile }
if (-not $Account) { Write-Host 'Could not tell which account is signed in. Pass -Account <uuid>.'; exit 1 }
if (-not (Test-Path $Root)) { Write-Host "No chat folder at $Root yet."; exit 1 }
foreach ($pair in @(@('Model', $Model), @('Effort', $Effort), @('FromModel', $FromModel))) {
    if ($pair[1] -and $pair[1] -notmatch '^[A-Za-z0-9._:-]{1,80}$') { Write-Host "-$($pair[0]) may only use letters, digits and . _ : -"; exit 1 }
}

$entries = Read-Entries $Root
$deleted = Get-DeletedIds $Root
$mine = @($entries | Where-Object { $_.Account -eq $Account -and -not $deleted.Contains((Get-Alias $_)) })
$known = @{ model = @{}; effort = @{} }
foreach ($entry in $entries) {
    foreach ($field in 'model', 'effort') { $v = Get-Field $entry.Data $field; if ($v -is [string] -and $v) { $known[$field][$v] = $true } }
}
Write-Host "Account $($Account.Substring(0, 8)): $($mine.Count) chats."
Write-Host ('Models in use:  ' + ((($mine | Group-Object { Get-Field $_.Data 'model' } | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) ($($_.Count))" })) -join ', '))
Write-Host ('Effort levels:  ' + ((($mine | Group-Object { Get-Field $_.Data 'effort' } | Sort-Object Count -Descending | ForEach-Object { "$($_.Name) ($($_.Count))" })) -join ', '))
if (-not $Model -and -not $Effort) { Write-Host "`nNothing to change: pass -Model and/or -Effort."; exit 0 }
foreach ($want in @(@('model', $Model), @('effort', $Effort))) {
    if ($want[1] -and -not $known[$want[0]].ContainsKey($want[1]) -and -not $AllowNewModel) {
        Write-Host "`nNo chat on this computer uses $($want[0]) '$($want[1])'. Known: $(($known[$want[0]].Keys | Sort-Object) -join ', ')."
        Write-Host 'If it is spelled right and you really want it, add -AllowNewModel.'
        exit 1
    }
}

# True when the chat's title contains any of the given texts (not case sensitive).
function Test-TitleMatch($Data, [string[]]$Needles) {
    $title = [string](Get-Field $Data 'title')
    foreach ($needle in $Needles) { if ($title.IndexOf($needle, [StringComparison]::OrdinalIgnoreCase) -ge 0) { return $true } }
    return $false
}

$picked = @($mine | Where-Object {
    ($IncludeArchived -or -not (Get-Field $_.Data 'isArchived')) -and
    (-not $Title -or (Test-TitleMatch $_.Data $Title)) -and
    (-not $FromModel -or (Get-Field $_.Data 'model') -eq $FromModel)
} | Sort-Object { Get-Activity $_.Data } -Descending)
$changes = @($picked | Where-Object { ($Model -and (Get-Field $_.Data 'model') -ne $Model) -or ($Effort -and (Get-Field $_.Data 'effort') -ne $Effort) })
$alreadyDone = $picked.Count - $changes.Count
$heldBack = 0
if ($Limit -gt 0 -and $changes.Count -gt $Limit) { $heldBack = $changes.Count - $Limit; $changes = @($changes | Select-Object -First $Limit) }
Write-Host "`n$($picked.Count) chats match: $($changes.Count) would change, $alreadyDone already have the requested values$(if ($heldBack) { ", $heldBack more held back by -Limit" })."
foreach ($entry in ($changes | Select-Object -First 25)) {
    $now = "$(Get-Field $entry.Data 'model') / $(Get-Field $entry.Data 'effort')"
    $next = "$(if ($Model) { $Model } else { Get-Field $entry.Data 'model' }) / $(if ($Effort) { $Effort } else { Get-Field $entry.Data 'effort' })"
    Write-Host ("  {0}`n      {1}  ->  {2}" -f (Get-Field $entry.Data 'title'), $now, $next)
}
if ($changes.Count -gt 25) { Write-Host "  ... and $($changes.Count - 25) more" }
if ($changes.Count -eq 0) { exit 0 }
if (-not $Apply) { Write-Host "`nPreview only. Quit that Claude Desktop window, then run again with -Apply."; exit 0 }

$windowName = if ($Profile) { "second window '$Profile'" } else { 'the normal Claude Desktop window' }
if (-not $customRoot -and (Test-DesktopRunning $Profile)) {
    Write-Host "`nClaude Desktop ($windowName) is running. Quit it fully (also from the system tray); this continues when it closes..."
    $stopFile = if ($Profile) { 'second-account\stop_second_window.bat' } else { 'stop_normal_window.bat' }
    Write-Host "Closing the window with the X is not enough. Quit from the tray icon, or double-click $stopFile in another window."
    while (Test-DesktopRunning $Profile) { Start-Sleep -Seconds 2 }
    Start-Sleep -Seconds 2
}
$backup = New-BackupDir $script:RepoRoot
$fields = @{}
if ($Model) { $fields['model'] = $Model }
if ($Effort) { $fields['effort'] = $Effort }
$done = 0
foreach ($entry in $changes) {
    try {
        Set-ChatFields $entry $fields $backup
        $done++
        Write-Host "  changed: $(Get-Field $entry.Data 'title')"
    } catch {
        Write-Host "  skipped: $(Get-Field $entry.Data 'title') - $($_.Exception.Message)"
    }
}
Write-Host "`nChanged $done chats. Backup of the original files: $backup"
Write-Host 'Reopen Claude Desktop, then send a message in one of them to see which model it uses.'
