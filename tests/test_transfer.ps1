# Tests for the PowerShell version. Run:  powershell -NoProfile -ExecutionPolicy Bypass -File tests\test_transfer.ps1
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\scripts\ClaudeAccounts.ps1')
$failures = 0
function Check([string]$Name, $Actual, $Expected) {
    if ($Actual -ceq $Expected) { Write-Host "ok   $Name" } else { Write-Host "FAIL $Name  (got '$Actual', expected '$Expected')"; $script:failures++ }
}

$A = '11111111-1111-1111-1111-111111111111'; $B = '22222222-2222-2222-2222-222222222222'; $W = '33333333-3333-3333-3333-333333333333'
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('cat-test-' + [guid]::NewGuid().ToString('N'))
$root = Join-Path $tmp 'claude-code-sessions'
function Write-Chat([string]$Account, [string]$Id, [string]$Extra = '') {
    $dir = Join-Path (Join-Path $root $Account) $W
    New-Item -ItemType Directory -Force $dir | Out-Null
    $json = '{"sessionId":"local_' + $Id + '","cliSessionId":"' + $Id + '","title":"' + $Id + '","cwd":"C:\\work\\app"' + $Extra + '}'
    [IO.File]::WriteAllText((Join-Path $dir "local_$Id.json"), $json, $script:Utf8NoBom)
}
try {
    # QuickJson: tricky content must not confuse the scanner.
    $tricky = '{"a":"quote \" brace } bracket ] \u00e9","n":12.5,"t":true,"f":false,"z":null,"o":{"x":"}","y":[1,{"q":"\\"}]},"l":[1,2]}'
    $top = [QuickJson]::TopLevel($tricky)
    Check 'string with escapes' $top['a'] ('quote " brace } bracket ] ' + [char]0x00e9)
    Check 'number' $top['n'] 12.5
    Check 'true' $top['t'] $true
    Check 'null' $top['z'] $null
    Check 'nested object kept raw' $top['o'].Text '{"x":"}","y":[1,{"q":"\\"}]}'
    Check 'remove keys keeps the rest verbatim' ([QuickJson]::RemoveKeys($tricky, [string[]]@('a', 'z', 'l'))) '{"n":12.5,"t":true,"f":false,"o":{"x":"}","y":[1,{"q":"\\"}]}}'

    # SetString replaces one top-level text field and leaves everything else exactly as written, or adds it.
    $doc = '{ "a": 1, "model": "old", "o": {"model": "inner"}, "z": "}" }'
    Check 'set existing field' ([QuickJson]::SetString($doc, 'model', 'new')) '{ "a": 1, "model": "new", "o": {"model": "inner"}, "z": "}" }'
    Check 'set adds a missing field' ([QuickJson]::SetString('{"a":1}', 'model', 'new')) '{"a":1,"model":"new"}'
    Check 'set adds to an empty object' ([QuickJson]::SetString('{}', 'model', 'new')) '{"model":"new"}'
    Check 'set true/false field' ([QuickJson]::SetBool('{"a":1,"isArchived":false}', 'isArchived', $true)) '{"a":1,"isArchived":true}'
    Check 'set true/false adds a missing field' ([QuickJson]::SetBool('{"a":1}', 'isArchived', $true)) '{"a":1,"isArchived":true}'
    Check 'set escapes quotes' ([QuickJson]::SetString('{"a":1}', 'k', 'x"y')) '{"a":1,"k":"x\"y"}'

    # Plan and copy.
    Write-Chat $A 'chat-1' ',"lastActivityAt":5,"interruptedByQuitAt":1'
    Write-Chat $A 'chat-2' ',"lastActivityAt":9'
    Write-Chat $A 'chat-4'
    [IO.File]::WriteAllText((Join-Path (Join-Path (Join-Path $root $A) $W) 'deleted_chat-4'), '')
    New-Item -ItemType Directory -Force (Join-Path (Join-Path $root $B) $W) | Out-Null
    $entries = Read-Entries $root
    $index = New-ChatIndex $entries
    $deleted = Get-DeletedIds $root
    Check 'reads 3 entries' $entries.Count 3
    Check 'plan: already there' (Get-ChatPlan $index $deleted 'chat-1' $root $A).Action 'have'
    Check 'plan: unknown chat' (Get-ChatPlan $index $deleted 'nope' $root $B).Action 'skip'
    Check 'plan: deleted chat is not brought back' (Get-ChatPlan $index $deleted 'chat-4' $root $B).Action 'skip'
    $plan = Get-ChatPlan $index $deleted 'chat-1' $root $B
    Check 'plan: copy' $plan.Action 'copy'
    Check 'home workspace' (Get-HomeWorkspace $root $A) $W
    Check 'home workspace of unknown account' (Get-HomeWorkspace $root '44444444-4444-4444-4444-444444444444') $null
    $dest = Copy-ChatInto $plan.Entry $root $B $W (Join-Path $tmp 'backup')
    $copied = [IO.File]::ReadAllText($dest)
    Check 'stale flag removed' $copied.Contains('interruptedByQuitAt') $false
    Check 'content kept' $copied.Contains('"title":"chat-1"') $true
    Check 'backup written' @(Get-ChildItem (Join-Path $tmp 'backup')).Count 1
    $refused = $false
    try { [void](Copy-ChatInto $plan.Entry $root $B $W (Join-Path $tmp 'backup')) } catch { $refused = $true }
    Check 'never overwrites' $refused $true
    $again = Get-ChatPlan (New-ChatIndex (Read-Entries $root)) $deleted 'chat-1' $root $B
    Check 'plan after copy' $again.Action 'have'

    # A second window has its own chat folder. The same account signed in there still lacks the chat, and the
    # chat can be copied from the first folder into the second.
    $root2 = Join-Path $tmp 'second\claude-code-sessions'
    New-Item -ItemType Directory -Force (Join-Path (Join-Path $root2 $A) $W) | Out-Null
    $both = New-Object System.Collections.Generic.List[object]
    foreach ($folder in @($root, $root2)) { foreach ($entry in (Read-Entries $folder)) { $both.Add($entry) } }
    $bothIndex = New-ChatIndex $both
    $cross = Get-ChatPlan $bothIndex $deleted 'chat-2' $root2 $A
    Check 'cross-window plan needs a copy even for the same account id' $cross.Action 'copy'
    Check 'cross-window source is the first folder' $cross.Entry.Root (Get-FullRoot $root)
    $crossDest = Copy-ChatInto $cross.Entry $root2 $A $W (Join-Path $tmp 'backup2')
    Check 'cross-window copy lands in the second folder' $crossDest.StartsWith((Get-FullRoot $root2)) $true
    $both2 = New-Object System.Collections.Generic.List[object]
    foreach ($folder in @($root, $root2)) { foreach ($entry in (Read-Entries $folder)) { $both2.Add($entry) } }
    Check 'cross-window plan after copy' (Get-ChatPlan (New-ChatIndex $both2) $deleted 'chat-2' $root2 $A).Action 'have'

    # Changing a chat's model edits only that field, backs the file up, and leaves no temporary files.
    $allEntries = Read-Entries $root
    $target = $allEntries | Where-Object { $_.Name -eq 'local_chat-2.json' }
    $before = [IO.File]::ReadAllText($target.Path)
    Set-ChatFields $target @{ model = 'claude-sonnet-5-5'; effort = 'medium' } (Join-Path $tmp 'backup3')
    $after = [IO.File]::ReadAllText($target.Path)
    Check 'model field added' $after.Contains('"model":"claude-sonnet-5-5"') $true
    Check 'rest of the file kept' $after.StartsWith($before.TrimEnd().TrimEnd('}')) $true
    Check 'original backed up' ([IO.File]::ReadAllText((Get-ChildItem (Join-Path $tmp 'backup3') | Select-Object -First 1).FullName)) $before
    Check 'no temporary files left' @(Get-ChildItem (Split-Path $target.Path) -Filter '*.tmp-*').Count 0

    # Profile names are validated and map to the second window's folders.
    Check 'profile folder' ((Get-SessionsRoot 'account2') -like '*ClaudeProfiles\account2\claude-code-sessions') $true
    $bad = $false
    try { [void](Get-AppFolder '..\evil') } catch { $bad = $true }
    Check 'bad profile name rejected' $bad $true
} finally {
    Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
}
if ($failures -gt 0) { Write-Host "$failures test(s) failed."; exit 1 }
Write-Host 'All tests passed.'
