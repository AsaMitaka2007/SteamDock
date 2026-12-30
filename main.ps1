# SteamDock - Steam games and friends for EdgeDock (Portside plugins).
#
# EdgeDock runs this file on a timer and draws the JSON rows it prints. A row's "run" value makes EdgeDock
# run this file again with those arguments and show the new rows at once, which is how every clickable
# part of the plugin works: views (friends / games / settings) and switches are all just arguments.
#
#   main.ps1                 home view
#   main.ps1 view friends       friends list (or: games, settings, home)
#   main.ps1 set online on      flip a setting and redraw the settings view
#   main.ps1 login              open the Steam sign in page in the default browser
#   main.ps1 focus "<title>"    bring the game window with this title to the front
#
# Only the list of friends and their state come from the network (Steam Web API); what is running on this
# PC and which games it is are read from the Steam folders on disk.
#
# Saved data lives in $env:PORTSIDE_DATA (state.json, friends-cache.json, oauth.json, steamid.txt).
# secrets.json next to this file is optional and lets the plugin work without pasting an API key; see README.
param([string]$Cmd = '', [string]$Arg1 = '', [string]$Arg2 = '')

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
$Data = if ($env:PORTSIDE_DATA) { $env:PORTSIDE_DATA } else { Join-Path $env:TEMP 'steamdock' }
New-Item -ItemType Directory -Force -Path $Data | Out-Null
# Load-only: dot-source (or run) with -Cmd __lib to get the helper functions without drawing anything.
# The test script uses it to check the parsers against fixture files; EdgeDock never passes it.
$script:LoadOnly = ($Cmd -eq '__lib')


# Reads a JSON object as a plain hashtable on every PowerShell: 5.1 has no ConvertFrom-Json -AsHashtable,
# and the PSCustomObject it does return is awkward to add properties to.
function Read-JsonMap([string]$path) {
    if (-not (Test-Path $path)) { return @{} }
    try {
        $o = [IO.File]::ReadAllText($path) | ConvertFrom-Json
        $h = @{}
        if ($o) { foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value } }
        return $h
    } catch { return @{} }
}

# ---------------------------------------------------------------- state and settings

# Settings live in one small JSON file. It is a hashtable on purpose: Add-Member on a PSCustomObject
# that came from ConvertFrom-Json fails on some built-in properties, a hashtable has no such traps.
function State { return Read-JsonMap (Join-Path $Data 'state.json') }
function Save-State($s) { [IO.File]::WriteAllText((Join-Path $Data 'state.json'), ($s | ConvertTo-Json -Depth 5), (New-Object Text.UTF8Encoding $false)) }

function Setting($s, $k, $def) {
    if ($s -and $s.ContainsKey($k) -and $null -ne $s[$k]) { return $s[$k] }
    return $def
}
function On($s, $k) { return [bool](Setting $s $k $false) }

function Account-File { Join-Path $Data 'account.json' }
function Account-Load { return Read-JsonMap (Account-File) }
function Account-Save($a) {
    [IO.File]::WriteAllText((Account-File), ($a | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
}

# Portside 2.10+ draws the plugin.json "settings" array in its own Plugins settings page and hands the
# chosen values to each run as JSON in PORTSIDE_SETTINGS. Older hosts do not set it; the plugin then
# keeps its own row-based settings view and state.json switches as before.
$script:DefaultSettings = @{
    show_friends  = $true
    show_games    = $true
    seen          = 'all'
    sort          = 'status'
    friend_limit  = 30
    friend_limit_input = ''
    color_mode    = $true
    focus_window  = $true
    account_action = 'none'
}

function Parse-SettingsJson([string]$json) {
    if (-not $json) { return $null }
    try {
        $o = $json | ConvertFrom-Json
        $h = @{}
        if ($o) { foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = $p.Value } }
        return $h
    } catch { return $null }
}

# Effective settings: plugin defaults, overridden by the host's PORTSIDE_SETTINGS when present, else by
# the old state.json values. "sort" is normalised to status/name (old state used Chinese labels).
function Merge-Settings($hostMap, $saved) {
    $eff = @{}
    foreach ($k in $script:DefaultSettings.Keys) { $eff[$k] = $script:DefaultSettings[$k] }
    if ($null -ne $hostMap) {
        foreach ($k in $script:DefaultSettings.Keys) {
            if ($hostMap.ContainsKey($k) -and $null -ne $hostMap[$k]) { $eff[$k] = $hostMap[$k] }
        }
    } elseif ($saved) {
        foreach ($k in $script:DefaultSettings.Keys) {
            if ($saved.ContainsKey($k) -and $null -ne $saved[$k]) { $eff[$k] = $saved[$k] }
        }
    }
    foreach ($k in @('show_friends', 'show_games', 'focus_window')) { $eff[$k] = [bool]$eff[$k] }
    $sort = [string]$eff['sort']
    if ($sort -eq '名字优先') { $sort = 'name' } elseif ($sort -eq '状态优先') { $sort = 'status' }
    if ($sort -ne 'name' -and $sort -ne 'status') { $sort = 'status' }
    $eff['sort'] = $sort
    # seen: all | online | playing. old online_only boolean maps to online.
    $seen = [string]$eff['seen']
    if ($seen -notin @('all', 'online', 'playing')) { $seen = 'all' }
    $legacy = $null
    if ($null -ne $hostMap -and $hostMap.ContainsKey('online_only')) { $legacy = $hostMap['online_only'] }
    elseif ($saved -and $saved.ContainsKey('online_only')) { $legacy = $saved['online_only'] }
    if ($null -ne $legacy -and [bool]$legacy) { $seen = 'online' }
    $eff['seen'] = $seen
    # friend_limit: 1..200, 0 = show all (the plugin defaults to 30 so a big list does not fill the panel)
    $lim = 0
    [int]::TryParse([string]$eff['friend_limit'], [ref]$lim) | Out-Null
    # A manual number typed in "好友显示数量（手输）" overrides the slider when it is a valid 1..200.
    $typed = 0
    if ([int]::TryParse(([string]$eff['friend_limit_input']).Trim(), [ref]$typed) -and $typed -ge 1 -and $typed -le 200) { $lim = $typed }
    if ($lim -lt 0) { $lim = 0 }
    if ($lim -gt 200) { $lim = 200 }
    $eff['friend_limit'] = $lim
    $eff['friend_limit_input'] = [string]$eff['friend_limit_input']
    $cm = $eff['color_mode']
    if ($cm -is [bool]) { $eff['color_mode'] = $cm }
    else { $eff['color_mode'] = ([string]$cm -notin @('off', 'false', '0', '')) }
    return $eff
}

$script:HostSettings = Parse-SettingsJson $env:PORTSIDE_SETTINGS
$script:HasHostSettings = ($null -ne $script:HostSettings)

$saved = State
$st = Merge-Settings $script:HostSettings $saved
$view = if ($saved['view']) { [string]$saved['view'] } else { 'home' }

# ---------------------------------------------------------------- arguments
#
# EdgeDock quotes each item of a row's "run" array as one PowerShell argument (Plugins.cs, Single()). The
# names Cmd/Arg1/Arg2 do not collide with PowerShell's own $args, which would otherwise swallow them.
$act = $Cmd.ToLowerInvariant()
$p1 = $Arg1
$p2 = $Arg2

$out = @()

function Emit($rows) {
    @{ rows = $rows } | ConvertTo-Json -Depth 8 -Compress
    exit 0
}

# ---------------------------------------------------------------- helpers

# Brings the window whose title is given to the front. Called from the 'focus' action while the process
# EdgeDock is waiting on is still running: it must be quick and must not print anything.
function Focus-Find([string]$title) {
    $all = @([SteamDock.Win]::TopWindows())
    $hit = $all | Where-Object { $_.Title -eq $title } | Select-Object -First 1
    if (-not $hit) {
        # the client can add a suffix (" - Steam", " (DX11)") or trim the title after launch
        $hit = $all | Where-Object { $_.Title.StartsWith($title) -or $title.StartsWith($_.Title) } | Select-Object -First 1
    }
    if (-not $hit) {
        # last resort: ignore case, spaces and punctuation ("Escape From Tarkov" vs "EscapeFromTarkov")
        $nn = Normalize $title
        if ($nn) {
            $hit = $all | Where-Object { (Normalize $_.Title) -eq $nn -or (Normalize $_.Title).StartsWith($nn) } | Select-Object -First 1
        }
    }
    return $hit
}

function Focus-Window([string]$title) {
    if (-not $title) { return $false }
    . (Join-Path $PSScriptRoot 'win.ps1')
    $hit = Focus-Find $title
    if (-not $hit) { return $false }
    [void][SteamDock.Win]::Focus($hit.Handle)
    return $true
}

# Focus by process id: a running game's window may belong to a child process or its title may have
# changed since the list was drawn, so the pid is resolved again and its children are followed.
function Focus-Pid([int]$processId) {
    if ($processId -le 0) { return $false }
    . (Join-Path $PSScriptRoot 'win.ps1')
    $all = @([SteamDock.Win]::TopWindows())
    $hit = $all | Where-Object { [int]$_.Pid -eq $processId } | Select-Object -First 1
    if (-not $hit) {
        try {
            $procs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue)
            $ids = @($processId)
            $grew = $true
            while ($grew) {
                $grew = $false
                foreach ($q in $procs) {
                    $qid = [int]$q.ProcessId
                    if ($ids -contains $qid) { continue }
                    if ($ids -contains [int]$q.ParentProcessId) { $ids += $qid; $grew = $true }
                }
            }
            $hit = $all | Where-Object { $ids -contains [int]$_.Pid } | Select-Object -First 1
        } catch { }
    }
    if (-not $hit) { return $false }
    [void][SteamDock.Win]::Focus($hit.Handle)
    return $true
}

# Starts a helper (the sign in listener) without waiting for it. -File with plain arguments: titles and
# paths may carry quotes or unicode, and the encoded-command form had to be re-quoted by hand.
function Start-Background([string]$file, [string[]]$argList) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + $file + '" ' + (($argList | ForEach-Object { '"' + ("$_").Replace('"', '\"') + '"' }) -join ' ')
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $PSScriptRoot
    [System.Diagnostics.Process]::Start($psi) | Out-Null
}

# ---------------------------------------------------------------- Steam folders on disk

function Steam-Path {
    # SteamDock's own tests point this at a fake tree; normal runs never set it.
    if ($env:SD_STEAM_TEST) { return $env:SD_STEAM_TEST }
    $keys = @('HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam')
    foreach ($k in $keys) {
        try { $p = (Get-ItemProperty -Path $k -ErrorAction Stop).SteamPath; if ($p) { return ($p -replace '/', '\') } } catch { }
    }
    foreach ($p in @((Join-Path ${env:ProgramFiles(x86)} 'Steam'), (Join-Path $env:ProgramFiles 'Steam'))) {
        if ($p -and (Test-Path $p)) { return $p }
    }
    return $null
}

function Read-Vdf([string]$path) {
    try { return [IO.File]::ReadAllText($path) } catch { return $null }
}

# Steam local accounts -> SteamID64. No sign in needed: the folder is the user's own.
function Local-Accounts {
    $sp = Steam-Path; if (-not $sp) { return @() }
    $txt = Read-Vdf (Join-Path $sp 'config\loginusers.vdf'); if (-not $txt) { return @() }
    $list = @()
    foreach ($m in [regex]::Matches($txt, '"(\d{17})"\s*\{([^}]*)\}', 'Singleline')) {
        $block = $m.Groups[2].Value
        $name = ([regex]::Match($block, '"PersonaName"\s*"([^"]*)"')).Groups[1].Value
        $persona = ([regex]::Match($block, '"PersonaName"\s*"([^"]*)"')).Groups[1].Value
        $most = ([regex]::Match($block, '"MostRecent"\s*"(\d)"')).Groups[1].Value -eq '1'
        $list += [pscustomobject]@{ SteamId = $m.Groups[1].Value; Name = $persona; MostRecent = $most }
    }
    return $list
}

# Library folders, including the one the client is installed in.
function Library-Folders {
    $sp = Steam-Path; if (-not $sp) { return @() }
    $seen = New-Object System.Collections.Generic.List[string]
    # libraryfolders.vdf is sometimes written by a JSON dump, so a path may arrive with doubled
    # backslashes ("D:\SteamLibrary"); collapse them before using it.
    $add = { param($p)
        if ($p) {
            $q = $p.Replace('/', [char]92)
            $bs = [string][char]92
            while ($q.Contains($bs + $bs)) { $q = $q.Replace($bs + $bs, $bs) }
            if (-not ($seen -contains $q)) { $seen.Add($q) }
        } }
    & $add $sp
    $txt = Read-Vdf (Join-Path $sp 'steamapps\libraryfolders.vdf')
    if ($txt) {
        foreach ($m in [regex]::Matches($txt, '"path"\s*"([^"]+)"')) { & $add $m.Groups[1].Value }
        # older clients used numeric keys and no path line
        if ($txt -notmatch '"path"') { foreach ($m in [regex]::Matches($txt, '"\d+"\s*"([A-Za-z]:[^"]+)"')) { & $add $m.Groups[1].Value } }
    }
    return $seen
}

# Installed games: appid -> name, install dir, whether the client considers it in use (StateFlags 4).
function Installed-Games {
    $map = @{}
    foreach ($lib in (Library-Folders)) {
        $dir = Join-Path $lib 'steamapps'
        if (-not (Test-Path $dir)) { continue }
        Get-ChildItem -Path $dir -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue | ForEach-Object {
            $t = Read-Vdf $_.FullName; if (-not $t) { return }
            $id = ([regex]::Match($t, '"appid"\s*"(\d+)"')).Groups[1].Value
            $name = ([regex]::Match($t, '"name"\s*"([^"]*)"')).Groups[1].Value
            $flags = 0; [int]::TryParse(([regex]::Match($t, '"StateFlags"\s*"(\d+)"')).Groups[1].Value, [ref]$flags) | Out-Null
            $inst = ([regex]::Match($t, '"installdir"\s*"([^"]*)"')).Groups[1].Value
            if ($id) { $map[$id] = [pscustomobject]@{ AppId = $id; Name = $name; Dir = $inst; Lib = $lib; Flags = $flags } }
        }
    }
    return $map
}

# Game names for ids not installed here (friends' games, HTTP calls). Filled lazily.
function Game-Name([string]$id) {
    $id = "$id"
    if (-not $id) { return $null }
    # Looked up fresh: the client installs and removes games while the panel is open, and the lookup is
    # only used for friends (a handful per draw), so a cache would mostly be a source of stale names.
    $m = Installed-Games
    if ($m.ContainsKey($id)) { $found = $m[$id].Name } else { $found = $null }
    return $found
}

# ---------------------------------------------------------------- running on this PC

# Every Steam game that is running right now.
#   1. Games the client tracks itself: StateFlags 4 in appmanifest_<id>.acf.
#   2. Steam.exe started with -applaunch <id> (how the client starts a game; also covers games in
#      libraries that are not installed here any more).
# Games added to Steam as "non-Steam game" are matched by process name or command line, so a window the
# user has renamed still gets its row.
function Get-RunningGames {
    $games = Installed-Games
    $all = @()      # one object per running game
    $seen = @{}

    # 1. The client marks what it is running: StateFlags 4 on the game's appmanifest.
    foreach ($g in $games.Values) {
        if (($g.Flags -band 4) -ne 0) {
            $all += [pscustomobject]@{ AppId = $g.AppId; Name = $g.Name; Title = $null; Pid = 0; Exe = $null; Kind = 'client' }
            $seen[$g.AppId] = $true
        }
    }

    # 2. Launches the client started with -applaunch <id>; covers a library that is not installed here
    #    any longer, and a game whose state file was not updated.
    $procs = @()
    try { $procs = @(Get-CimInstance Win32_Process -ErrorAction SilentlyContinue) } catch { }
    foreach ($p in $procs) {
        $cl = [string]$p.CommandLine
        if (-not $cl) { continue }
        if ($p.Name -ieq 'steam.exe' -or $p.Name -ieq 'steamwebhelper.exe') {
            $m = [regex]::Match($cl, '-applaunch\s+(\d+)')
            if ($m.Success -and -not $seen[$m.Groups[1].Value]) {
                $id = $m.Groups[1].Value
                $seen[$id] = $true
                $name = if ($games.ContainsKey($id)) { $games[$id].Name } else { "App $id" }
                $all += [pscustomobject]@{ AppId = $id; Name = $name; Title = $null; Pid = 0; Exe = $null; Kind = 'launch' }
            }
        }
    }

    # 3. Games added to Steam as "non-Steam games" have no state file. Steam's own shortcuts file lists
    #    them; a process whose command line names the exe is the same test the client uses.
    $shortcuts = Join-Path $env:APPDATA 'Steam\steamapps\shortcuts.vdf'
    if (Test-Path $shortcuts) {
        try {
            $txt = [Text.Encoding]::UTF8.GetString([IO.File]::ReadAllBytes($shortcuts))
            # binary VDF: \x01 marks an object, \x02 a string, key and value are NUL-terminated
            foreach ($m in [regex]::Matches($txt, '\x02exe\x00([^\x00]+)\x00')) {
                $exePath = $m.Groups[1].Value
                $leaf = [IO.Path]::GetFileNameWithoutExtension(($exePath -replace '/', '\'))
                if (-not $leaf) { continue }
                $run = @($procs | Where-Object { $_.Name -ieq ($leaf + '.exe') } | Select-Object -First 1)
                if ($run.Count -gt 0 -and -not $seen[$leaf]) {
                    $seen[$leaf] = $true
                    $all += [pscustomobject]@{ AppId = ''; Name = $leaf; Title = $null; Pid = [int]$run[0].ProcessId; Exe = $leaf; Kind = 'shortcut' }
                }
            }
        } catch { }
    }

    # 4. A window whose title is the game's name tells us where to jump. The client's state can be
    #    stale, so a game with no window and no running process is dropped: a crashed game should not
    #    sit in the list. The process test is deliberately narrow - our own scan process also mentions
    #    the game's folder on its command line, so only the process' own names are looked at.
    $wins = @()
    try { . (Join-Path $PSScriptRoot 'win.ps1'); $wins = @([SteamDock.Win]::TopWindows()) } catch { }
    $out = @()
    foreach ($r in $all) {
        $hit = $wins | Where-Object { $_.Title -eq $r.Name -or $_.Title -like "$($r.Name) -*" -or $_.Title -like "* - $($r.Name)" } | Select-Object -First 1
        if ($hit) { $r.Title = $hit.Title; $r.Pid = [int]$hit.Pid }
        if (-not $r.Title -and $r.Pid -gt 0) {
            # the shortcut branch already knows the pid; take its window even when the title differs
            $w = $wins | Where-Object { [int]$_.Pid -eq $r.Pid } | Select-Object -First 1
            if ($w) { $r.Title = $w.Title }
        }
        if (-not $r.Title) {
            if ($r.Kind -eq 'launch') { continue }   # -applaunch on the client but no window: do not show
            if ($r.Kind -eq 'client') {
                $g = $games[$r.AppId]
                if (-not $g -or -not $g.Dir) { continue }
                # proof that it is really running: a process whose exe sits in the game's install folder
                $lib = ($g.Lib).ToLowerInvariant()
                $dir = "$lib\steamapps\common\$(($g.Dir).ToLowerInvariant())"
                $found = @($procs | Where-Object { $_.ExecutablePath -and $_.ExecutablePath.ToLowerInvariant().StartsWith($dir) })
                if ($found.Count -eq 0) { continue }   # stale flag: nothing is running
                $pids = @($found | ForEach-Object { [int]$_.ProcessId })
                # games often start a launcher/renderer as a child process; include the whole tree
                $grew = $true
                while ($grew) {
                    $grew = $false
                    foreach ($q in $procs) {
                        $qid = [int]$q.ProcessId
                        if ($pids -contains $qid) { continue }
                        if ($pids -contains [int]$q.ParentProcessId) { $pids += $qid; $grew = $true }
                    }
                }
                $w = $wins | Where-Object { $pids -contains [int]$_.Pid } | Select-Object -First 1
                if ($w) { $r.Title = $w.Title; $r.Pid = [int]$w.Pid }
                else { $r.Pid = $pids[0] }   # keep the proof: the click can still focus it later
            }
            # 'shortcut': its process was seen in step 3, keep the row even without a window
        }
        $out += $r
    }
    return $out
}

# ---------------------------------------------------------------- Steam Web API

function Http-Get([string]$url, [int]$timeout = 8000) {
    try {
        $req = [System.Net.HttpWebRequest]::Create($url)
        $req.Timeout = $timeout
        $req.ReadWriteTimeout = $timeout
        $req.UserAgent = 'SteamDock/1.0'
        $resp = $req.GetResponse()
        $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
        $body = $sr.ReadToEnd()
        $sr.Close(); $resp.Close()
        return $body
    } catch {
        # 403/401 mean the key is wrong or the profile is private; the view shows "读取失败" without
        # stopping the rest of the panel. Keep the reason so the row can say a little more.
        $script:LastHttpError = $_.Exception.Message
        return $null
    }
}
function Http-Post([string]$url, [string]$body, [int]$timeout = 9000) {
    try {
        $req = [System.Net.HttpWebRequest]::Create($url)
        $req.Method = 'POST'
        $req.ContentType = 'application/x-www-form-urlencoded'
        $req.Timeout = $timeout
        $req.ReadWriteTimeout = $timeout
        $req.UserAgent = 'SteamDock/1.0'
        $bytes = [Text.Encoding]::UTF8.GetBytes($body)
        $req.ContentLength = $bytes.Length
        $st = $req.GetRequestStream(); $st.Write($bytes, 0, $bytes.Length); $st.Close()
        $resp = $req.GetResponse()
        $sr = New-Object System.IO.StreamReader($resp.GetResponseStream(), [Text.Encoding]::UTF8)
        $text = $sr.ReadToEnd()
        $sr.Close(); $resp.Close()
        return $text
    } catch { return $null }
}
function J($text) {
    if (-not $text) { return $null }
    try { return ($text | ConvertFrom-Json) } catch { return $null }
}

function Steam-Account {
    # who we are: the saved login, or the most recent local account when the user asked to use it
    $f = Join-Path $Data 'account.json'
    if (Test-Path $f) { try { return ([IO.File]::ReadAllText($f) | ConvertFrom-Json) } catch { } }
    return $null
}

function Account-Key($a) {
    if (-not $a) { return $null }
    return (Setting $a 'api_key' $null)
}

# GetPlayerSummaries needs at most 100 ids per call.
function Fetch-Players([string[]]$ids, [string]$key) {
    $buckets = @()
    for ($i = 0; $i -lt $ids.Count; $i += 100) { $buckets += ,@($ids[$i..([Math]::Min($i + 99, $ids.Count - 1))]) }
    $res = @()
    foreach ($b in $buckets) {
        $url = "https://api.steampowered.com/ISteamUser/GetPlayerSummaries/v0002/?key=$([uri]::EscapeDataString($key))&steamids=$($b -join ',')"
        $j = J (Http-Get $url)
        if ($j -and $j.response -and $j.response.players) { $res += @($j.response.players) }
    }
    return $res
}

function Fetch-FriendIds([string]$key, [string]$steamid) {
    if (-not $key -or -not $steamid) { return @() }
    $url = "https://api.steampowered.com/ISteamUser/GetFriendList/v0001/?key=$([uri]::EscapeDataString($key))&steamid=$steamid&relationship=friend"
    $j = J (Http-Get $url)
    if ($j -and $j.friendslist -and $j.friendslist.friends) {
        return @($j.friendslist.friends | ForEach-Object { [string]$_.steamid })
    }
    return @()
}

# Friends: GetFriendList needs a key too; it returns friends' ids and the order is by name, not by state.
# We keep the result so the view can be built even when one call fails.
function Friends-Cache {
    $f = Join-Path $Data 'friends.json'
    if (Test-Path $f) { try { return ([IO.File]::ReadAllText($f) | ConvertFrom-Json) } catch { } }
    return $null
}
function Save-Friends($list) {
    [IO.File]::WriteAllText((Join-Path $Data 'friends.json'), ($list | ConvertTo-Json -Depth 6), (New-Object Text.UTF8Encoding $false))
}

function Status-Key($p) {
    # persona_state: 0 offline, 1 online, 2 busy, 3 away, 4 snooze, 5 looking to trade, 6 looking to play
    if (-not $p) { return 'gray' }
    $game = $p.gameid -and "$($p.gameid)" -ne '' -and "$($p.gameid)" -ne '0'
    # a private profile can hide "in game" while personastate still says offline: the purple dot then
    # means "this person is playing but their profile keeps it quiet"
    if ($p.communityvisibilitystate -eq 1) { return 'purple' }
    switch ([int]$p.personastate) {
        0 { return $(if ($p.gameextrainfo) { 'blue' } else { 'gray' }) }
        1 { return $(if ($game) { 'lgreen' } else { 'green' }) }
        2 { return 'red' }
        3 { return 'yellow' }
        4 { return 'yellow' }
        5 { return 'green' }
        6 { return 'green' }
        default { return 'gray' }
    }
}
function Status-Text($p) {
    if (-not $p) { return '离线' }
    switch ([int]$p.personastate) {
        0 { return '离线' }
        1 { return $(if ($p.gameid -and "$($p.gameid)" -ne '0') { '游戏中' } else { '在线' }) }
        2 { return '请勿打扰' }
        3 { return '离开' }
        4 { return '离开回来' }
        5 { return '想交易' }
        6 { return '想玩游戏' }
        default { return '在线' }
    }
}

function Playing-Text($p) {
    if ($p -and $p.gameextrainfo) { return [string]$p.gameextrainfo }
    if ($p -and $p.gameid -and "$($p.gameid)" -ne '0') {
        $n = Game-Name "$($p.gameid)"
        if ($n) { return $n }
        return "游戏 #$($p.gameid)"
    }
    return $null
}

function Ago([long]$epoch) {
    if ($epoch -le 0) { return '' }
    $d = [DateTime]::UtcNow - [DateTimeOffset]::FromUnixTimeSeconds($epoch).UtcDateTime
    if ($d.TotalMinutes -lt 1) { return '刚刚' }
    if ($d.TotalMinutes -lt 60) { return "$([int]$d.TotalMinutes) 分钟前" }
    if ($d.TotalHours -lt 24) { return "$([int]$d.TotalHours) 小时前" }
    return "$([int]$d.TotalDays) 天前"
}

# ---------------------------------------------------------------- OAuth (optional alternative to an API key)

# Steam's OpenID sign in is the only way a third party can learn who the user is without a key.
# We open it in the default browser; the redirect comes back to localhost with the steamid in the query.
function Login-Start {
    # going to sign in again clears the "signed out" marker left by logout
    $a = Account-Load
    if ($a['signed_out']) { $a.Remove('signed_out'); Account-Save $a }
    $port = 27961
    try { $l = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $port); $l.Start(); $l.Stop() } catch { return $null }
    $returnTo = "http://127.0.0.1:$port/callback"
    $realm = "http://127.0.0.1:$port/"
    $url = 'https://steamcommunity.com/openid/login?' + (@(
        'openid.ns=http://specs.openid.net/auth/2.0',
        'openid.mode=checkid_setup',
        'openid.return_to=' + [uri]::EscapeDataString($returnTo),
        'openid.realm=' + [uri]::EscapeDataString($realm),
        'openid.identity=http://specs.openid.net/auth/2.0/identifier_select',
        'openid.claimed_id=http://specs.openid.net/auth/2.0/identifier_select'
    ) -join '&')
    # the listener thread serves the one callback EdgeDock's browser makes after sign in
    Start-Background (Join-Path $PSScriptRoot 'listener.ps1') @('-Port', "$port", '-DataDir', $Data)
    Start-Process $url
    return $url
}

# ---------------------------------------------------------------- views

# The coloured dot a status gets. EdgeDock draws a row's icon at 16 px; the PNG is a solid disc with a
# white ring, 32 px so the downscale keeps the edge. A row whose icon file is missing still has the
# status in words in its sub.
$script:StatusColor = @{
    green  = 'green.png'; lgreen = 'lgreen.png'; yellow = 'yellow.png'
    red    = 'red.png';    gray   = 'gray.png';   purple = 'purple.png'; blue = 'blue.png'
}

# Text colour for a friend row, mirroring the dot: in game light green, online light blue, away amber,
# do-not-disturb red, offline grey, private purple. Applied to the whole row (color) unless color_mode off.
# Portside's Theme.Ink lightens/darkens a colour against the panel background so it stays readable.
$script:StatusInk = @{
    green  = '#57CBDE'   # online: light blue
    lgreen = '#8BD450'   # in game: light green
    yellow = '#E8B93F'   # away
    red    = '#E5645C'   # do not disturb
    gray   = '#8A8F98'   # offline
    purple = '#B388FF'   # private
    blue   = '#57CBDE'   # playing on this PC (own games use default text for now)
}

# Portside 2.12 accepts per-row text colours: "color" for title+sub, "title_color"/"sub_color" to
# override one part. Values must be #RRGGBB; anything else is ignored by the host.
function Tint-Valid([string]$hex) {
    if (-not $hex) { return $null }
    $h = $hex.Trim()
    if ($h -match '^#[0-9a-fA-F]{6}$') { return $h }
    return $null
}

function Row($title, $sub = $null, $icon = $null, $glyph = $null, $open = $null, $run = $null, $key = $null, $color = $null, $titleColor = $null, $subColor = $null) {
    $r = [ordered]@{ title = $title }
    if ($sub) { $r.sub = $sub }
    # EdgeDock resolves "icon" inside the plugin folder (Plugins.cs Inside(dir, name)), so the path must
    # be relative to the folder ("icons/green.png"), not just the file name: with a bare name Inside()
    # returns null and the row falls back to the plugin's grey glyph, which is why no colour showed.
    if ($icon) {
        $rel = 'icons/' + $icon
        if (Test-Path (Join-Path $PSScriptRoot $rel)) { $r.icon = $rel }
    }
    if (-not $r.icon -and $glyph) { $r.glyph = $glyph }
    if ($open) { $r.open = $open }
    if ($run) { $r.run = $run }
    if ($key) { $r.key = $key }
    $c = Tint-Valid $color; if ($c) { $r.color = $c }
    $tc = Tint-Valid $titleColor; if ($tc) { $r.title_color = $tc }
    $sc = Tint-Valid $subColor; if ($sc) { $r.sub_color = $sc }
    return $r
}

function Refresh-Persona($acct) {
    if (-not $acct['steamid'] -or -not $acct['api_key']) { return }
    if ($acct['persona_checked_at'] -and ([DateTimeOffset]::UtcNow.ToUnixTimeSeconds() - [long]$acct['persona_checked_at']) -lt 3600) { return }
    $p = @(Fetch-Players @($acct['steamid']) $acct['api_key'])
    if ($p.Count -gt 0) {
        $acct['persona'] = [string]$p[0].personaname
        $acct['persona_checked_at'] = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        Account-Save $acct
    }
}

# With a host that renders plugin.json "settings" the in-plugin settings view is not needed at all:
# everything (toggles, account, sync) lives in EdgeDock's Plugins page. Older hosts get the row view.
function Settings-Name { return '设置' }
function Settings-NavRow { if ($script:HasHostSettings) { return $null } else { return (Row (Settings-Name) $null $null 'E713' $null @('view', 'settings') 'v_settings') } }

function Friends-View($s) {
    $rows = @()
    $acct = Account-Load
    Refresh-Persona $acct
    if (-not $acct['api_key'] -or -not $acct['steamid']) {
        $rows += Row '还没有连接 Steam' '点一下登录' 'gray.png' $null $null @('login')
        $rows += Settings-NavRow
        return $rows
    }
    # The friend id list comes from GetFriendList (written by "同步好友列表"), but if the user has not
    # synced yet the profile's own friend list is not the only way: GetPlayerSummaries can also take
    # the ids of a public friend list only. So the list is fetched on demand when missing.
    $cache = Friends-Cache
    $ids = @()
    if ($cache -and $cache.steamids) { $ids = @($cache.steamids) }
    if ($ids.Count -eq 0) {
        $ids = @(Fetch-FriendIds $acct['api_key'] $acct['steamid'])
        if ($ids.Count -gt 0) { Save-Friends ([pscustomobject]@{ steamids = $ids; at = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }) }
    }
    $players = @()
    if ($ids.Count -gt 0) { $players = @(Fetch-Players $ids $acct['api_key']) }

    # No inline controls here: Portside treats any plugin that emits a row with type/key (sliders, switches,
    # choices) as a "dials" plugin and then refuses to place it in the window list ("list"); the filter,
    # sort and count live in the native Plugins settings page (plugin.json -> settings) instead.

    if ($players.Count -gt 0) {
        $only = [string](Setting $s 'seen' 'all')
        $byName = ((Setting $s 'sort' 'status') -eq 'name')
        if ($only -eq 'online') { $players = @($players | Where-Object { [int]$_.personastate -ne 0 }) }
        elseif ($only -eq 'playing') { $players = @($players | Where-Object { $_.gameid -and "$($_.gameid)" -ne '0' }) }
        if ($byName) {
            $sorted = $players | Sort-Object @{ Expression = { [int]$_.personastate -eq 0 } }, @{ Expression = { [string]$_.personaname } }
        } else {
            $sorted = $players | Sort-Object `
                @{ Expression = { [int]$_.personastate -eq 0 } }, `
                @{ Expression = { if ($_.gameid -and "$($_.gameid)" -ne '0') { 0 } else { 1 } } }, `
                @{ Expression = { [string]$_.personaname } }
        }
        $sorted = @($sorted)
        $limit = [int](Setting $s 'friend_limit' 30)
        $total = $sorted.Count
        if ($limit -gt 0 -and $sorted.Count -gt $limit) { $sorted = @($sorted[0..($limit - 1)]) }
        $colored = [bool](Setting $s 'color_mode' $true)
        foreach ($p in $sorted) {
            $key = Status-Key $p
            $icon = if ($colored) { $script:StatusColor[$key] } else { 'gray.png' }
            $ink = if ($colored) { $script:StatusInk[$key] } else { $null }
            $sub = Playing-Text $p
            if (-not $sub) { $sub = Status-Text $p }
            if ([int]$p.personastate -eq 0 -and $p.lastlogoff) { $sub = '离线 · ' + (Ago ([long]$p.lastlogoff)) }
            # colour first, and the state in words in the sub as well: the row is readable even if the
            # icon file cannot be loaded at all. Only "open" here - EdgeDock lets "run" win over "open",
            # so giving both made the click re-run the script instead of opening the chat window.
            $rows += Row ([string]$p.personaname) $sub $icon $null "steam://friends/message/$($p.steamid)" $null $null $ink
        }
        if ($limit -gt 0 -and $total -gt $limit) {
            # lock glyph instead of a sentence: the count is capped in the Plugins settings page
            $rows += Row ("还有 $($total - $limit) 个好友") $null $null 'E72E'
        }
    }
    if ($players.Count -eq 0) {
        if ($ids.Count -eq 0) {
            $bad = ($script:LastHttpError -match '403|401|Forbidden|Unauthorized')
            $why = if ($bad) { 'API Key 不对' } elseif ($script:LastHttpError) { '好友列表读不到' } else { '还没有好友列表' }
            $rows += Row $why $(if ($bad) { '在设置里检查 API Key' } else { '在设置里同步一次或检查 API Key' }) 'yellow.png' $null $null @('view', 'settings')
        } else {
            $rows += Row '读取好友失败' '检查网络或 API Key' 'red.png' $null $null @('view', 'friends')
        }
    }
    $rows += Row '本机游戏' $null $null 'E7FC' $null @('view', 'games')
    $rows += Settings-NavRow
    return $rows
}

function Normalize([string]$t) { return ($t -replace '[^\p{L}\p{N}]', '').ToLowerInvariant() }

function Games-View($s) {
    $rows = @()
    $running = @(Get-RunningGames)
    if ($running.Count -eq 0) {
        $rows += Row '没有正在运行的游戏' '启动 Steam 游戏后会出现在这里' $null 'E7FC'
    } else {
        $wins = @()
        try { $wins = @([SteamDock.Win]::TopWindows()) } catch { }
        foreach ($r in $running) {
            # find a window to jump to when the state file had no exact title
            if (-not $r.Title) {
                $nn = Normalize $r.Name
                $hit = $wins | Where-Object { (Normalize $_.Title) -eq $nn -or (Normalize $_.Title).StartsWith($nn) } | Select-Object -First 1
                if ($hit) { $r.Title = $hit.Title; $r.Pid = $hit.Pid }
            }
            if (On $s 'focus_window') {
                if ($r.Title) {
                    # the click focuses the window at once, before the rows are printed (see 'focus' action)
                    $rows += Row $r.Name '正在运行 · 点击跳转' 'blue.png' $null $null @('focus', $r.Title)
                } elseif ($r.Pid -gt 0) {
                    # a window can appear after the list was drawn; the click resolves the pid again
                    $rows += Row $r.Name '运行中 · 点击跳转' 'blue.png' $null $null @('focuspid', "$($r.Pid)")
                } else {
                    $rows += Row $r.Name '运行中 · 窗口未找到' 'blue.png'
                }
            } elseif ($r.AppId) {
                $rows += Row $r.Name $(if ($r.Title) { '正在运行 · 点击打开 Steam' } else { '运行中 · 窗口在后台' }) 'blue.png' $null "steam://rungameid/$($r.AppId)"
            } else {
                $rows += Row $r.Name '运行中' 'blue.png'
            }
        }
    }
    $rows += Row '好友列表' $null $null 'E774' $null @('view', 'friends')
    $rows += Settings-NavRow
    return $rows
}

function Settings-View($s) {
    # With a native-settings host there is no separate in-plugin settings page any more: all toggles and
    # the account/sync actions live in EdgeDock's Plugins page. Kept for old hosts only.
    if ($script:HasHostSettings) { return (Home-View $s) }
    $rows = @()
    $rows += Row '好友列表' $null $null $null
    $rows += Row '显示好友列表' $(if (On $s 'show_friends') { '开' } else { '关' }) $(if (On $s 'show_friends') { 'green.png' } else { 'gray.png' }) $null $null @('set', 'show_friends', $(if (On $s 'show_friends') { 'off' } else { 'on' })) 'set_show_friends'
    $rows += Row '只显示在线好友' $(if (On $s 'online_only') { '开' } else { '关' }) $(if (On $s 'online_only') { 'green.png' } else { 'gray.png' }) $null $null @('set', 'online_only', $(if (On $s 'online_only') { 'off' } else { 'on' })) 'set_online_only'
    $sortNow = [string](Setting $s 'sort' 'status')
    $rows += Row '好友列表排序' $(if ($sortNow -eq 'name') { '名字优先' } else { '状态优先' }) $null 'E8CB' $null @('set', 'sort', $(if ($sortNow -eq 'name') { 'status' } else { 'name' })) 'set_sort'

    $rows += Row '本机游戏' $null $null $null
    $rows += Row '显示本机游戏' $(if (On $s 'show_games') { '开' } else { '关' }) $(if (On $s 'show_games') { 'green.png' } else { 'gray.png' }) $null $null @('set', 'show_games', $(if (On $s 'show_games') { 'off' } else { 'on' })) 'set_show_games'
    $rows += Row '点游戏时跳到窗口' $(if (On $s 'focus_window') { '开' } else { '关' }) $(if (On $s 'focus_window') { 'green.png' } else { 'gray.png' }) $null $null @('set', 'focus_window', $(if (On $s 'focus_window') { 'off' } else { 'on' })) 'set_focus'

    $rows += Row 'Steam 账号' $null $null $null
    $rows += Account-Rows
    $rows += Row '提示' $null $null $null
    $rows += Row '点好友打开聊天' '走 Steam 好友聊天窗口' $null 'E8F2'
    $rows += Row '返回' $null $null 'E72C' $null @('view', 'home') 'back'
    return $rows
}

# Account / API key / sync rows shared by the old settings view and the account view.
function Account-Rows {
    $out = @()
    $acct = Account-Load
    Refresh-Persona $acct
    if ($acct['persona'] -or $acct['steamid']) {
        $who = if ($acct['persona']) { [string]$acct['persona'] } else { [string]$acct['steamid'] }
        $out += Row ("已连接：" + $who) '点一下断开' $null 'E8D7' $null @('logout') 'logout'
    } else {
        $out += Row '连接 Steam 账号' '在浏览器里登录' $null 'E72E' $null @('login') 'login'
    }
    if ($acct['api_key']) {
        $out += Row 'Steam Web API Key' '已设置' 'green.png' $null 'https://steamcommunity.com/dev/apikey' $null 'apikey_hint'
    } else {
        $out += Row 'Steam Web API Key' '还没设置 · 去申请' 'yellow.png' $null 'https://steamcommunity.com/dev/apikey' $null 'apikey_hint'
        $out += Row '把 API Key 存进 secrets.json' '见插件文件夹里的 README' $null 'E70F' (Join-Path $PSScriptRoot 'README.md') $null 'apikey_file'
    }
    if ($acct['steamid'] -and $acct['api_key']) { $out += Row '同步好友列表' $null $null 'E72C' $null @('sync') 'sync' }
    return $out
}

function Home-View($s) {
    $rows = @()
    # the first row is the entry point to the two lists; EdgeDock has no tabs of its own for plugins
    if (On $s 'show_games') { $rows += Row '本机游戏' '点击查看' $null 'E7FC' $null @('view', 'games') 'v_games' }
    if (On $s 'show_friends') { $rows += Row '好友' '点击查看' $null 'E774' $null @('view', 'friends') 'v_friends' }
    if (-not (On $s 'show_games') -and -not (On $s 'show_friends')) {
        if ($script:HasHostSettings) { $rows += Row '清单都关掉了' '在 EdgeDock 的插件设置里打开' $null 'E713' $null $null 'v_none' }
        else { $rows += Row '清单都关掉了' '在设置里打开' $null 'E713' $null @('view', 'settings') 'v_none' }
    }
    $nav = Settings-NavRow
    if ($nav) { $rows += $nav }
    # On a native-settings host the account block is in the same place as the toggles: the EdgeDock
    # Plugins page, so the panel keeps just the two lists.
    return $rows
}

# ---------------------------------------------------------------- actions

if (-not $script:LoadOnly) {
# Settings values from Portside's Plugins page are passed in PORTSIDE_SETTINGS; when the user changes one
# the host re-runs the script (it may also pass "<key> <value>" as arguments). We save any of our setting
# keys into state.json so the old-host fallback sees the same value. account_action is one-shot: login /
# logout / sync run once per change, tracked by last_action in state.json.
$dialKeys = @('seen', 'sort', 'friend_limit', 'friend_limit_input', 'color_mode', 'show_friends', 'show_games', 'focus_window', 'account_action')
if ($act -eq 'account_action') {
    $choice = if ($p1) { $p1 } else { 'none' }
    if ($choice -ne 'none' -and $saved['last_action'] -ne $choice) {
        $saved['last_action'] = $choice
        Save-State $saved
        $script:PendingAccountAction = $choice
    }
    # keep the choice as is for display; the action block below picks it up
}
if ($dialKeys -contains $act) {
    $val = $p1
    if ($act -eq 'friend_limit') {
        $n = 30; [int]::TryParse($val, [ref]$n) | Out-Null
        if ($n -lt 1) { $n = 1 } elseif ($n -gt 200) { $n = 200 }
        $val = $n
    }
    $saved[$act] = $val; Save-State $saved
    # the host's own PORTSIDE_SETTINGS was already built before this run; keep the new value on top of it
    if ($script:HostSettings) { $script:HostSettings[$act] = $val }
    $st = Merge-Settings $script:HostSettings $saved
}
if ($script:PendingAccountAction) { $act = $script:PendingAccountAction }
switch ($act) {
    'view' {
        $v = if ($p1) { $p1 } else { 'home' }
        $saved['view'] = $v; Save-State $saved
        $view = $v
    }
    'set' {
        # legacy path only (hosts without PORTSIDE_SETTINGS); native settings are saved by EdgeDock itself
        if ($p1) {
            $val = $p2
            if ($val -eq 'on') { $val = $true } elseif ($val -eq 'off') { $val = $false }
            $saved[$p1] = $val; Save-State $saved
            $st = Merge-Settings $null $saved
        }
        $view = 'settings'
    }
    'sync' {
        $acct = Account-Load
        if ($acct['api_key']) {
            $ids = @(Fetch-FriendIds $acct['api_key'] $acct['steamid'])
            if ($ids.Count -gt 0) { Save-Friends ([pscustomobject]@{ steamids = $ids; at = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds() }) }
        }
        $view = if ($script:HasHostSettings) { 'home' } else { 'settings' }
    }
    'login' {
        $u = Login-Start
        $view = if ($u -and $script:HasHostSettings) { 'home' } elseif ($u) { 'friends' } else { 'settings' }
    }
    'logout' {
        foreach ($f in @('friends.json')) {
            $p = Join-Path $Data $f
            if (Test-Path $p) { Remove-Item $p -Force -ErrorAction SilentlyContinue }
        }
        # a marker instead of just deleting account.json: otherwise the local account found on disk
        # would be picked up again on the very next draw and "断开" would look like it did nothing
        Account-Save @{ signed_out = $true }
        $view = if ($script:HasHostSettings) { 'home' } else { 'settings' }
    }
    'friend' {
        # steam://friends/message/<id> opens the chat window, there is no state to change
        $view = 'friends'
    }
    'focus' {
        # Focus synchronously, before printing. EdgeDock waits for this process to print and exit, and
        # the old background helper (sleep 1.2 s, then find the window by title) burned that budget
        # and could miss the window when the client had renamed it - the click looked dead.
        [void](Focus-Window $p1)
        $view = 'games'
    }
    'focuspid' {
        $num = 0
        [int]::TryParse($p1, [ref]$num) | Out-Null
        [void](Focus-Pid $num)
        $view = 'games'
    }
}

}

# ---------------------------------------------------------------- secrets / key

function Secrets-File { return (Join-Path $PSScriptRoot 'secrets.json') }

# A secrets.json next to this file (not in the repository) may carry the Web API key, so someone who
# installs the plugin only has to sign in. It is never shown in the UI or written into plugin.json.
function Apply-Secrets {
    $f = Join-Path $PSScriptRoot 'secrets.json'
    if (-not (Test-Path $f)) { return }
    $sec = Read-JsonMap $f
    if ($sec.Count -eq 0) { return }
    $a = Account-Load; $changed = $false
    foreach ($k in @('api_key', 'steamid', 'persona')) {
        if ($sec[$k] -and -not $a[$k]) { $a[$k] = [string]$sec[$k]; $changed = $true }
    }
    if ($changed) { Account-Save $a }
}
Apply-Secrets

# Without a sign in, the most recent Steam account found on this PC is used for the friend list call.
# That is not a login: it only names the account whose friends are asked for, which is fine on a
# personal machine where Steam is already signed in.
$acct = Account-Load
if (-not $acct['steamid'] -and $acct['signed_out'] -ne $true) {
    $loc = @(Local-Accounts)
    if ($loc.Count -gt 0) {
        $pick = @($loc | Where-Object { $_.MostRecent } | Select-Object -First 1)
        if ($pick.Count -eq 0) { $pick = @($loc | Select-Object -First 1) }
        $acct['steamid'] = $pick[0].SteamId
        if (-not $acct['persona']) { $acct['persona'] = $pick[0].Name }
        Account-Save $acct
    }
}

# ---------------------------------------------------------------- render

if ($script:LoadOnly) { return }
switch ($view) {
    'friends' { $out = @(Friends-View $st) }
    'games'   { $out = @(Games-View $st) }
    'settings'{ $out = @(Settings-View $st) }
    default   { $out = @(Home-View $st) }
}

# A helper that returns nothing (e.g. Settings-NavRow on a native-settings host) must not leave an
# empty slot in the JSON array: EdgeDock's reader would skip it but a null row is still noise.
Emit @($out | Where-Object { $null -ne $_ })
