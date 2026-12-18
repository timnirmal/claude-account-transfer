# Helpers shared by save_sessions.ps1 and restore_chats.ps1 (Windows PowerShell 5.1, built into Windows).
# Claude Desktop keeps one small index file per chat per account:
#   %APPDATA%\Claude\claude-code-sessions\<account uuid>\<workspace uuid>\local_<id>.json
# Every account's file for the same chat points at the same transcript through "cliSessionId", so a chat can be
# added to another account by copying its index file. Only index files are written; chat history is not touched.

Add-Type -AssemblyName System.Web.Extensions
$script:RepoRoot = Split-Path $PSScriptRoot -Parent   # exports\ and desktop-backups\ live here, not in scripts\
$script:Json = New-Object System.Web.Script.Serialization.JavaScriptSerializer
$script:Json.MaxJsonLength = [int]::MaxValue
$script:Json.RecursionLimit = 1000
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:UuidPattern = '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$'
# Flags Claude Desktop sets when a chat was cut off by quitting; they make no sense in a new account.
$script:StaleFlags = @('interruptedByQuitAt', 'interruptedUnseenResume', 'interruptedAwaitingPerson')

# A tiny, fast scanner for the big chat index files: it reads only the top-level fields (strings, numbers, booleans;
# nested objects and arrays are kept unparsed) and can drop top-level fields without touching anything else in the file.
if (-not ('QuickJson' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Text;

public class RawJson {
    string source; int start; int end;
    public RawJson(string source, int start, int end) { this.source = source; this.start = start; this.end = end; }
    public string Text { get { return source.Substring(start, end - start); } }
}

public static class QuickJson {
    static int SkipWs(string s, int i) { while (i < s.Length && char.IsWhiteSpace(s[i])) i++; return i; }

    static int SkipString(string s, int i) {
        i++;
        while (i < s.Length) {
            char c = s[i];
            if (c == '\\') i += 2; else if (c == '"') return i + 1; else i++;
        }
        throw new FormatException("unterminated string");
    }

    static int SkipValue(string s, int i) {
        char c = s[i];
        if (c == '"') return SkipString(s, i);
        if (c == '{' || c == '[') {
            int depth = 0;
            while (i < s.Length) {
                char d = s[i];
                if (d == '"') { i = SkipString(s, i); continue; }
                if (d == '{' || d == '[') depth++;
                else if (d == '}' || d == ']') { depth--; if (depth == 0) return i + 1; }
                i++;
            }
            throw new FormatException("unterminated value");
        }
        while (i < s.Length && ",}] \t\r\n".IndexOf(s[i]) < 0) i++;
        return i;
    }

    static string Unescape(string s) {
        if (s.IndexOf('\\') < 0) return s;
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < s.Length; i++) {
            char c = s[i];
            if (c != '\\') { sb.Append(c); continue; }
            i++;
            char e = s[i];
            if (e == 'n') sb.Append('\n'); else if (e == 't') sb.Append('\t'); else if (e == 'r') sb.Append('\r');
            else if (e == 'b') sb.Append('\b'); else if (e == 'f') sb.Append('\f');
            else if (e == 'u') { sb.Append((char)Convert.ToInt32(s.Substring(i + 1, 4), 16)); i += 4; }
            else sb.Append(e);
        }
        return sb.ToString();
    }

    // Walks the top-level members of a JSON object, calling back with each key and the span of the whole member.
    delegate void Member(string key, int memberStart, int valueStart, int valueEnd);

    static void Walk(string s, Member visit) {
        int i = SkipWs(s, 0);
        if (i >= s.Length || s[i] != '{') throw new FormatException("not a JSON object");
        i++;
        while (true) {
            i = SkipWs(s, i);
            if (i >= s.Length) throw new FormatException("unterminated object");
            if (s[i] == '}') break;
            if (s[i] == ',') { i++; continue; }
            if (s[i] != '"') throw new FormatException("expected a key");
            int memberStart = i;
            i = SkipString(s, i);
            string key = Unescape(s.Substring(memberStart + 1, i - memberStart - 2));
            i = SkipWs(s, i);
            if (s[i] != ':') throw new FormatException("expected a colon");
            i = SkipWs(s, i + 1);
            int valueStart = i;
            i = SkipValue(s, i);
            visit(key, memberStart, valueStart, i);
        }
    }

    public static Dictionary<string, object> TopLevel(string s) {
        Dictionary<string, object> result = new Dictionary<string, object>();
        Walk(s, delegate(string key, int memberStart, int vs, int ve) {
            char c = s[vs];
            if (c == '"') result[key] = Unescape(s.Substring(vs + 1, ve - vs - 2));
            else if (c == '{' || c == '[') result[key] = new RawJson(s, vs, ve);
            else {
                string raw = s.Substring(vs, ve - vs);
                if (raw == "true") result[key] = true;
                else if (raw == "false") result[key] = false;
                else if (raw == "null") result[key] = null;
                else result[key] = double.Parse(raw, CultureInfo.InvariantCulture);
            }
        });
        return result;
    }

    static string Quote(string v) {
        StringBuilder sb = new StringBuilder("\"");
        foreach (char c in v) {
            if (c == '"') sb.Append("\\\"");
            else if (c == '\\') sb.Append("\\\\");
            else if (c < ' ') sb.Append("\\u").Append(((int)c).ToString("x4"));
            else sb.Append(c);
        }
        return sb.Append('"').ToString();
    }

    public static string SetString(string s, string key, string value) { return SetRaw(s, key, Quote(value)); }

    public static string SetBool(string s, string key, bool value) { return SetRaw(s, key, value ? "true" : "false"); }

    // The same JSON with one top-level field set to a new value (added if it is missing);
    // everything else is left exactly as written.
    static string SetRaw(string s, string key, string quoted) {
        int valueStart = -1;
        int valueEnd = -1;
        Walk(s, delegate(string k, int memberStart, int vs, int ve) {
            if (k == key && valueStart < 0) { valueStart = vs; valueEnd = ve; }
        });
        if (valueStart >= 0) return s.Substring(0, valueStart) + quoted + s.Substring(valueEnd);
        int close = s.LastIndexOf('}');
        string before = s.Substring(0, close).TrimEnd();
        string separator = before.EndsWith("{") ? "" : ",";
        return before + separator + Quote(key) + ":" + quoted + s.Substring(close);
    }

    // The same JSON with the named top-level members removed; every kept member is copied exactly as written.
    public static string RemoveKeys(string s, string[] keys) {
        List<string> kept = new List<string>();
        Walk(s, delegate(string key, int memberStart, int vs, int ve) {
            if (Array.IndexOf(keys, key) < 0) kept.Add(s.Substring(memberStart, ve - memberStart));
        });
        return "{" + string.Join(",", kept.ToArray()) + "}";
    }
}
"@
}

function Get-Field($Data, [string]$Key) {
    if ($Data.ContainsKey($Key)) { return $Data[$Key] }
    return $null
}

function Read-JsonFile([string]$Path) {
    return $script:Json.DeserializeObject([System.IO.File]::ReadAllText($Path, $script:Utf8NoBom))
}

# A second Claude Desktop window started by second-account\open_second_claude.bat keeps its own data (its own
# sign-in and chat list) in %USERPROFILE%\ClaudeProfiles\<name>. Without a profile name, everything below means the
# normal Claude Desktop window.
function Get-AppFolder([string]$Profile) {
    if (-not $Profile) {
        if (-not $env:APPDATA) { throw 'APPDATA is not set.' }
        return (Join-Path $env:APPDATA 'Claude')
    }
    if ($Profile -notmatch '^[A-Za-z0-9_-]{1,40}$') { throw 'A profile name may only use letters, digits, - and _.' }
    return (Join-Path $env:USERPROFILE "ClaudeProfiles\$Profile")
}

function Get-SessionsRoot([string]$Profile) {
    return (Join-Path (Get-AppFolder $Profile) 'claude-code-sessions')
}

# Every chat folder that exists on this computer: the normal window's and each second window's.
function Get-KnownRoots {
    $roots = @()
    $default = Get-SessionsRoot
    if (Test-Path $default) { $roots += $default }
    $profiles = Join-Path $env:USERPROFILE 'ClaudeProfiles'
    if (Test-Path $profiles) {
        foreach ($dir in (Get-ChildItem $profiles -Directory)) {
            $root = Join-Path $dir.FullName 'claude-code-sessions'
            if (Test-Path $root) { $roots += $root }
        }
    }
    return , $roots
}

function Get-FullRoot([string]$Root) { return ([System.IO.Path]::GetFullPath($Root)).TrimEnd('\') }

function Get-SignedInAccount([string]$Profile) {
    try { $config = Read-JsonFile (Join-Path (Get-AppFolder $Profile) 'config.json') } catch { return $null }
    $account = Get-Field $config 'lastKnownAccountUuid'
    if ($account -is [string] -and $account -match $script:UuidPattern) { return $account }
    return $null
}

function Get-AccountFolders([string]$Root) {
    if (-not (Test-Path $Root)) { return @() }
    return @(Get-ChildItem $Root -Directory | Where-Object { $_.Name -match $script:UuidPattern } | Sort-Object Name)
}

# The workspace folder an account really uses: the one holding the most chats (newest wins a tie).
function Get-HomeWorkspace([string]$Root, [string]$Account) {
    $folders = @(Get-ChildItem (Join-Path $Root $Account) -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -match $script:UuidPattern })
    if ($folders.Count -eq 0) { return $null }
    $best = $folders | Sort-Object `
        @{ Expression = { @(Get-ChildItem $_.FullName -Filter 'local_*.json' -File).Count }; Descending = $true }, `
        @{ Expression = { $_.LastWriteTime }; Descending = $true } | Select-Object -First 1
    return $best.Name
}

# Every chat index file as an object with Path, Name, Account, Root, Data (the top-level fields) and Written.
function Read-Entries([string]$Root) {
    $entries = New-Object System.Collections.Generic.List[object]
    foreach ($file in (Get-ChildItem -Path (Join-Path $Root '*\*\local_*.json') -File -ErrorAction SilentlyContinue)) {
        try { $data = [QuickJson]::TopLevel([System.IO.File]::ReadAllText($file.FullName, $script:Utf8NoBom)) } catch { continue }
        if ($data -is [System.Collections.IDictionary] -and (Get-Field $data 'cliSessionId') -is [string]) {
            $entries.Add([pscustomobject]@{ Path = $file.FullName; Name = $file.Name; Account = $file.Directory.Parent.Name
                                            Root = (Get-FullRoot $Root); Data = $data; Written = $file.LastWriteTime })
        }
    }
    return , $entries
}

function Get-DeletedIds([string]$Root) {
    $ids = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($file in (Get-ChildItem -Path (Join-Path $Root '*\*\deleted_*') -File -ErrorAction SilentlyContinue)) {
        [void]$ids.Add($file.Name.Substring('deleted_'.Length))
    }
    return , $ids
}

function Get-Alias($Entry) { return ($Entry.Name -replace '\.json$', '') -replace '^local_', '' }

function Get-Activity($Data) {
    $value = Get-Field $Data 'lastActivityAt'
    if ($value -is [ValueType] -and $value -isnot [bool]) { return [double]$value }
    return [double]0
}

# The Claude Desktop programs that are running: the normal window's, with -Profile a second window's, or -All of them.
# Closing a window with its X button leaves these running in the tray. The claude command-line tool (same file name)
# is never included.
function Get-DesktopProcesses([string]$Profile, [switch]$All) {
    $desktop = @(Get-CimInstance Win32_Process -Filter "Name='Claude.exe'" -ErrorAction SilentlyContinue |
        Where-Object { $_.ExecutablePath -match 'WindowsApps\\Claude_|\\AnthropicClaude\\|\\Programs\\Claude\\' })
    if ($All) { return $desktop }
    if ($Profile) {
        $pattern = 'ClaudeProfiles\\' + [regex]::Escape($Profile) + '("|\s|$)'
        return @($desktop | Where-Object { $_.CommandLine -match $pattern })
    }
    return @($desktop | Where-Object { $_.CommandLine -notmatch 'ClaudeProfiles\\' })
}

function Test-DesktopRunning([string]$Profile) {
    return (@(Get-DesktopProcesses $Profile).Count -gt 0)
}

function New-ChatIndex($Entries) {
    $index = @{}
    foreach ($entry in $Entries) {
        $session = $entry.Data['cliSessionId']
        if (-not $index.ContainsKey($session)) { $index[$session] = New-Object System.Collections.Generic.List[object] }
        $index[$session].Add($entry)
    }
    return $index
}

# What adding a chat to $Account (in the chat folder $TargetRoot) would do. Action is 'have', 'copy' (Entry is the file
# to copy from, which may be in another window's folder) or 'skip' (Detail says why).
function Get-ChatPlan($Index, $Deleted, [string]$Session, [string]$TargetRoot, [string]$Account) {
    if (-not $Index.ContainsKey($Session)) { return @{ Action = 'skip'; Detail = 'no chat index file found for it on this computer' } }
    $sources = $Index[$Session]
    $targetFull = Get-FullRoot $TargetRoot
    if (@($sources | Where-Object { $_.Root -eq $targetFull -and $_.Account -eq $Account }).Count -gt 0) { return @{ Action = 'have' } }
    if (@($sources | Where-Object { $Deleted.Contains((Get-Alias $_)) }).Count -gt 0) {
        return @{ Action = 'skip'; Detail = 'it was deleted in Claude Desktop' }
    }
    $newest = $sources | Sort-Object @{ Expression = { Get-Activity $_.Data }; Descending = $true }, @{ Expression = { $_.Written }; Descending = $true } | Select-Object -First 1
    return @{ Action = 'copy'; Entry = $newest }
}

# Write a chat's index file into the target account. Never overwrites; backs the source file up first.
function Copy-ChatInto($Entry, [string]$Root, [string]$Account, [string]$Workspace, [string]$BackupDir) {
    $target = Join-Path (Join-Path $Root $Account) $Workspace
    $dest = Join-Path $target $Entry.Name
    if ((Test-Path $dest) -or (Test-Path (Join-Path $target ('deleted_' + (Get-Alias $Entry))))) {
        throw 'the target already has this chat or a deletion marker for it'
    }
    New-Item -ItemType Directory -Force $BackupDir | Out-Null
    Copy-Item $Entry.Path (Join-Path $BackupDir ($Entry.Account.Substring(0, 8) + '-' + $Entry.Name))
    $text = [QuickJson]::RemoveKeys([System.IO.File]::ReadAllText($Entry.Path, $script:Utf8NoBom), [string[]]$script:StaleFlags)
    $bytes = $script:Utf8NoBom.GetBytes($text)
    $stream = [System.IO.File]::Open($dest, [System.IO.FileMode]::CreateNew, [System.IO.FileAccess]::Write)  # never replaces a file Claude made
    try { $stream.Write($bytes, 0, $bytes.Length) } catch { $stream.Dispose(); Remove-Item $dest -ErrorAction SilentlyContinue; throw }
    $stream.Dispose()
    return $dest
}

# Changes top-level text fields (for example model) of one chat's index file, leaving everything else as it was.
# The file is backed up first, rewritten through a temporary file, and checked to still be valid JSON; if the check
# fails the original is put back.
function Set-ChatFields($Entry, [hashtable]$Fields, [string]$BackupDir) {
    New-Item -ItemType Directory -Force $BackupDir | Out-Null
    $backupName = $Entry.Account.Substring(0, 8) + '-' + $Entry.Name
    for ($n = 2; Test-Path (Join-Path $BackupDir $backupName); $n++) { $backupName = "$n-" + $Entry.Account.Substring(0, 8) + '-' + $Entry.Name }
    Copy-Item $Entry.Path (Join-Path $BackupDir $backupName)
    $text = [System.IO.File]::ReadAllText($Entry.Path, $script:Utf8NoBom)
    foreach ($key in $Fields.Keys) {
        if ($Fields[$key] -is [bool]) { $text = [QuickJson]::SetBool($text, $key, [bool]$Fields[$key]) }
        else { $text = [QuickJson]::SetString($text, $key, [string]$Fields[$key]) }
    }
    [void]$script:Json.DeserializeObject($text)   # throws if the result is not valid JSON
    $check = [QuickJson]::TopLevel($text)
    foreach ($key in $Fields.Keys) { if ($check[$key] -ne $Fields[$key]) { throw "could not set $key" } }
    $temp = $Entry.Path + '.tmp-' + [guid]::NewGuid().ToString('N').Substring(0, 6)
    [System.IO.File]::WriteAllText($temp, $text, $script:Utf8NoBom)
    $leftover = $temp + '.old'
    try { [System.IO.File]::Replace($temp, $Entry.Path, $leftover) } catch { Remove-Item $temp -ErrorAction SilentlyContinue; throw }
    Remove-Item $leftover -ErrorAction SilentlyContinue
}

function New-BackupDir([string]$Base) {
    return (Join-Path $Base ('desktop-backups\' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6)))
}
