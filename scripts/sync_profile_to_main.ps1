# Carries one second window's changes over to the MAIN Claude Desktop window, in two steps:
#   1. copies chats the second window has and main does not (and, if asked, archives chats it archived)
#   2. carries over deletions: chats deleted in the second window are deleted in main too (you must type DELETE;
#      a chat you used in main after it was deleted there is left alone; every file is backed up and can be undone)
# Needs the main Claude Desktop window closed while it writes; it waits for you to quit it. Because this ends any Claude
# Code session running inside the main window, start it from Explorer (double-click the .bat), not from inside Claude.
# A copy of what was printed is kept in exports\sync-last-run.txt.
#   -From <name>    the second window to take changes from (default account2)
#   -NoDelete       only copy chats, do not carry deletions over
#   -PreviewOnly    show what would happen and change nothing
param([string]$From = 'account2', [switch]$NoDelete, [switch]$PreviewOnly)
$ErrorActionPreference = 'Stop'
$here = $PSScriptRoot
New-Item -ItemType Directory -Force (Join-Path (Split-Path $here -Parent) 'exports') | Out-Null
try { Start-Transcript -Path (Join-Path (Split-Path $here -Parent) 'exports\sync-last-run.txt') -Force | Out-Null } catch { }
try {
    Write-Host "Carrying changes from the '$From' window to the main window."
    Write-Host ''
    Write-Host '--- Step 0: save the chat list from the second window ---'
    $global:LASTEXITCODE = 0     # a script that finishes normally leaves this untouched, so start from a known value
    & (Join-Path $here 'save_sessions.ps1') -Profile $From
    if ($global:LASTEXITCODE -ne 0) { throw "Could not save from '$From'. Open that window, sign in, open its Code tab and try again." }
    Write-Host ''
    Write-Host '--- Step 1: copy new chats into the main window ---'
    if ($PreviewOnly) { & (Join-Path $here 'restore_chats.ps1') } else { & (Join-Path $here 'restore_chats.ps1') -Apply }
    if (-not $NoDelete) {
        Write-Host ''
        Write-Host '--- Step 2: carry over deletions into the main window ---'
        if ($PreviewOnly) { & (Join-Path $here 'delete_chats.ps1') -SyncDeletionsFrom $From }
        else { & (Join-Path $here 'delete_chats.ps1') -SyncDeletionsFrom $From -Apply }
    }
    Write-Host ''
    Write-Host 'Finished. Reopen Claude Desktop to see the result. Everything that was changed is backed up in desktop-backups\.'
} finally {
    try { Stop-Transcript | Out-Null } catch { }
}
