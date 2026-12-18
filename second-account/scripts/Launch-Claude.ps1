param([string]$Name = 'account2')
# Opens a separate Claude Desktop window with its own sign-in, so two accounts can be open at once.
# Each name gets its own profile folder in %USERPROFILE%\ClaudeProfiles (outside this repo, never commit it).
# Open another account with a different name, e.g.  Launch-Claude.ps1 -Name work
if ($Name -notmatch '^[A-Za-z0-9_-]{1,40}$') { throw 'Use only letters, digits, - and _ in the name.' }
. (Join-Path $PSScriptRoot 'AppLauncher.ps1')
$profileDir = Join-Path $env:USERPROFILE "ClaudeProfiles\$Name"
New-Item -ItemType Directory -Force $profileDir | Out-Null
Start-ClaudeWithArguments "--user-data-dir=`"$profileDir`""
