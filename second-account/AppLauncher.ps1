# Starts Claude Desktop with command-line arguments (used by Launch-Claude.ps1, deliver_login_link.ps1 and forward_login_link.ps1).
#
# A Microsoft Store app can only be started through its app identity. Newer versions of Claude Desktop add a second start
# entry, "ClaudeDirect", that runs it as a plain desktop program, which is the one that accepts command-line arguments
# such as --user-data-dir. This tries that entry first, then the original "Claude" entry, then the claude-desktop.exe
# shortcut, and logs which one worked (never the arguments, which can contain a sign-in link) to
# %TEMP%\claude-second-window.log.

function Get-ClaudeStartEntries {
    $entries = @()
    $package = Get-AppxPackage -Name '*Claude*' | Select-Object -First 1
    if ($package) {
        $ids = @((Get-AppxPackageManifest $package).Package.Applications.Application | ForEach-Object { $_.Id })
        foreach ($id in 'ClaudeDirect', 'Claude') { if ($ids -contains $id) { $entries += "$($package.PackageFamilyName)!$id" } }
    }
    if ($entries.Count -eq 0) {
        $app = Get-StartApps | Where-Object Name -eq 'Claude' | Select-Object -First 1
        if ($app) { $entries += $app.AppID }
    }
    return $entries
}

function Start-ClaudeWithArguments([string]$Arguments) {
    $log = Join-Path $env:TEMP 'claude-second-window.log'
    function Note([string]$Text) { Add-Content -Path $log -Value ("{0}  {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Text) }
    $lastError = $null
    $entries = @(Get-ClaudeStartEntries)
    if ($entries.Count -gt 0) {
        if (-not ('AppLauncher' -as [type])) {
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
        }
        foreach ($entry in $entries) {
            try {
                $processId = [AppLauncher]::Launch($entry, $Arguments)
                Note "started through '$($entry.Split('!')[1])' (process $processId)"
                return
            } catch {
                $lastError = $_.Exception.Message
                Note "'$($entry.Split('!')[1])' failed: $lastError"
            }
        }
    }
    # Last resorts: the claude-desktop.exe shortcut the new version registers, then regular (non-Store) installs.
    $alias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\claude-desktop.exe'
    $candidates = @($alias) + @('Programs\Claude\Claude.exe', 'AnthropicClaude\Claude.exe' | ForEach-Object { Join-Path $env:LOCALAPPDATA $_ })
    foreach ($exe in $candidates) {
        if (Test-Path $exe) {
            try { Start-Process $exe -ArgumentList $Arguments; Note "started through $(Split-Path $exe -Leaf)"; return }
            catch { $lastError = $_.Exception.Message; Note "$(Split-Path $exe -Leaf) failed: $lastError" }
        }
    }
    throw "Could not start Claude Desktop. Last error: $lastError  (details: $log)"
}
