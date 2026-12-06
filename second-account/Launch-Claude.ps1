param([string]$Name = 'account2')
# Opens a separate Claude Desktop window with its own sign-in, so two accounts can be open at once.
# Each name gets its own profile folder in %USERPROFILE%\ClaudeProfiles (outside this repo, never commit it).
# Open another account with a different name, e.g.  Launch-Claude.ps1 -Name work
if ($Name -notmatch '^[A-Za-z0-9_-]{1,40}$') { throw 'Use only letters, digits, - and _ in the name.' }
$profileDir = Join-Path $env:USERPROFILE "ClaudeProfiles\$Name"
New-Item -ItemType Directory -Force $profileDir | Out-Null
$arguments = "--user-data-dir=`"$profileDir`""

# Microsoft Store installs can only be started through their app identity.
$app = Get-StartApps | Where-Object Name -eq 'Claude' | Select-Object -First 1
if ($app) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
[ComImport, Guid("2e941141-7f97-4756-ba1d-9decde894a3d"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IApplicationActivationManager {
  [PreserveSig] int ActivateApplication([MarshalAs(UnmanagedType.LPWStr)] string appUserModelId, [MarshalAs(UnmanagedType.LPWStr)] string arguments, int options, out uint processId);
}
[ComImport, Guid("45BA127D-10A8-46EA-8AB7-56EA9078943C")] class ApplicationActivationManager {}
public static class AppLauncher {
  public static uint Launch(string aumid, string args) {
    var m = (IApplicationActivationManager)new ApplicationActivationManager();
    uint pid; int hr = m.ActivateApplication(aumid, args, 0, out pid);
    if (hr != 0) Marshal.ThrowExceptionForHR(hr);
    return pid;
  }
}
"@
    [void][AppLauncher]::Launch($app.AppID, $arguments)
    return
}

# Regular (non-Store) installs: start the program directly.
foreach ($relative in 'Programs\Claude\Claude.exe', 'AnthropicClaude\Claude.exe') {
    $exe = Join-Path $env:LOCALAPPDATA $relative
    if (Test-Path $exe) { Start-Process $exe -ArgumentList $arguments; return }
}
throw 'Could not find Claude Desktop. Is it installed?'
