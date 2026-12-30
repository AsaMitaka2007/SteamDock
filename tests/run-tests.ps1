# Parser checks for SteamDock, run while developing:  powershell -File tests\run-tests.ps1
# EdgeDock never runs this file. Everything it needs is in a fake Steam tree under the temp folder,
# so it does not touch the real Steam data of the machine it runs on.
param([string]$Root = '')
if (-not $Root) { $Root = Split-Path -Parent $PSScriptRoot }
$ErrorActionPreference = 'Stop'

$fake = Join-Path $env:TEMP 'steamdock-fixture'
Remove-Item -Recurse -Force $fake -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force -Path (Join-Path $fake 'config'), (Join-Path $fake 'steamapps') | Out-Null

function W($path, $text) { [IO.File]::WriteAllText($path, $text, (New-Object Text.UTF8Encoding $false)) }

W (Join-Path $fake 'config\loginusers.vdf') @"
"users"
{
	"76561198000000001"
	{
		"AccountName"		"testuser"
		"PersonaName"		"测试用户"
		"MostRecent"		"1"
	}
	"76561198000000002"
	{
		"PersonaName"		"friend2"
	}
}
"@

W (Join-Path $fake 'steamapps\libraryfolders.vdf') @"
"libraryfolders"
{
	"0"
	{
		"path"		"$($fake -replace '\\','\\\\')"
	}
}
"@

W (Join-Path $fake 'steamapps\appmanifest_730.acf') @"
"AppState"
{
	"appid"		"730"
	"name"		"Counter-Strike 2"
	"StateFlags"		"4"
	"installdir"		"csgo"
}
"@
W (Join-Path $fake 'steamapps\appmanifest_105600.acf') @"
"AppState"
{
	"appid"		"105600"
	"name"		"Terraria"
	"StateFlags"		"6"
	"installdir"		"Terraria"
}
"@

# Point the parser at the fake tree. The functions read $env:SD_STEAM_TEST for their root when it is set.
$env:SD_STEAM_TEST = $fake
$env:PORTSIDE_DATA = Join-Path $fake 'data'
$fail = 0; $pass = 0
function Check($name, $cond, $detail = '') {
    if ($cond) { $script:pass++; Write-Host "  pass  $name" -ForegroundColor Green }
    else {
        $script:fail++
        $val = "$cond"
        if (-not $detail) { $detail = "value=[$val]" }
        Write-Host "  FAIL  $name  $detail" -ForegroundColor Red
    }
}

. (Join-Path $Root 'main.ps1') -Cmd __lib

# --- parsers ------------------------------------------------------------------
$loc = @(Local-Accounts)
Check 'loginusers: two accounts' ($loc.Count -eq 2)
Check 'loginusers: steamid parsed' ($loc[0].SteamId -eq '76561198000000001')
Check 'loginusers: persona name' ($loc[0].Name -eq '测试用户')

$libs = @(Library-Folders)
Check 'library folders: fake root' ($libs.Count -ge 1)

$games = Installed-Games
Check 'appmanifest: csgo installed' ($games.ContainsKey('730'))
Check 'appmanifest: terraria installed' ($games.ContainsKey('105600'))
Check 'appmanifest: terraria running too' (($games['105600'].Flags -band 4) -ne 0)
Check 'appmanifest: csgo marked running' (($games['730'].Flags -band 4) -ne 0)

$pj = Get-Content (Join-Path $Root 'plugin.json') -Raw -Encoding UTF8 | ConvertFrom-Json
Check 'plugin.json icon file exists' ($pj.icon -and (Test-Path (Join-Path $Root $pj.icon))) "icon=[$($pj.icon)]"
Check 'plugin.json needs 2.12 for row colours' ($pj.needs -eq '2.12') "needs=[$($pj.needs)]"

# Row colours (Portside 2.12): color / title_color / sub_color must be valid #RRGGBB and only emitted when
# set; invalid values are dropped (the host ignores them anyway).
$rc = Row 'x' 's' 'green.png' $null $null $null $null '#8BD450'
Check 'Row color passes through' ($rc.color -eq '#8BD450') "got=[$($rc.color)]"
$rcBad = Row 'x' 's' 'green.png' $null $null $null $null 'lgreen'
Check 'Row invalid color dropped' (-not $rcBad.color) "got=[$($rcBad.color)]"
$rcParts = Row 'x' 's' 'green.png' $null $null $null $null '#8BD450' '#57CBDE' '#8A8F98'
Check 'Row title_color/sub_color pass through' ($rcParts.title_color -eq '#57CBDE' -and $rcParts.sub_color -eq '#8A8F98')
$ink = $script:StatusInk
Check 'StatusInk: online light blue' ($ink['green'] -eq '#57CBDE') "got=$($ink['green'])"
Check 'StatusInk: in game light green' ($ink['lgreen'] -eq '#8BD450') "got=$($ink['lgreen'])"
Check 'StatusInk: offline grey' ($ink['gray'] -eq '#8A8F98') "got=$($ink['gray'])"

# plugin.json "settings" must follow Portside's schema (PluginSet.cs Want.Read) and match what main.ps1 reads.
Check 'plugin.json declares settings' ($pj.settings -and $pj.settings.Count -ge 5)
$badSetting = $null
foreach ($w in $pj.settings) {
    if ($w.key -notmatch '^[A-Za-z][A-Za-z0-9_]{0,40}$') { $badSetting = "key=$($w.key)" }
    if ($w.type -notin @('switch','number','choice','text','list')) { $badSetting = "type=$($w.type)" }
    if ($w.key -and -not $script:DefaultSettings.ContainsKey($w.key)) { $badSetting = "unused key=$($w.key)" }
}
Check 'plugin.json settings match main.ps1 defaults' (-not $badSetting) "$badSetting"
Check 'plugin.json has the show_friends switch' (@($pj.settings | Where-Object { $_.key -eq 'show_friends' -and $_.type -eq 'switch' }).Count -eq 1)
$sortWant = $pj.settings | Where-Object { $_.key -eq 'sort' }
Check 'plugin.json sort choice has status/name' ($sortWant.type -eq 'choice' -and @($sortWant.options | ForEach-Object { $_.value }) -join ',' -eq 'status,name')

# Effective settings: host env values win; without a host the old state.json values still apply.
$def = Merge-Settings $null $null
Check 'settings defaults: seen all' ($def['seen'] -eq 'all')
Check 'settings defaults: sort status' ($def['sort'] -eq 'status')
Check 'settings defaults: friend_limit 30' ($def['friend_limit'] -eq 30)
Check 'settings defaults: color_mode on' ($def['color_mode'] -eq $true)
$hostMap = Parse-SettingsJson '{"show_games":false,"sort":"name","seen":"playing","friend_limit":50,"color_mode":false}'
$eff = Merge-Settings $hostMap $null
Check 'settings from PORTSIDE_SETTINGS' ($eff['show_games'] -eq $false -and $eff['sort'] -eq 'name' -and $eff['seen'] -eq 'playing' -and $eff['friend_limit'] -eq 50 -and $eff['color_mode'] -eq $false -and $eff['show_friends'] -eq $true) "got=$($eff['show_games']),$($eff['sort']),$($eff['seen']),$($eff['friend_limit']),$($eff['color_mode'])"
Check 'old online_only maps to seen=online' ((Merge-Settings @{ online_only = $true } $null)['seen'] -eq 'online')
$typed = Merge-Settings @{ friend_limit = 30; friend_limit_input = ' 77 ' } $null
Check 'typed friend_limit overrides slider' ($typed['friend_limit'] -eq 77) "got=$($typed['friend_limit'])"
$typedBad = Merge-Settings @{ friend_limit = 30; friend_limit_input = 'abc' } $null
Check 'bad typed friend_limit falls back to slider' ($typedBad['friend_limit'] -eq 30) "got=$($typedBad['friend_limit'])"
$legacy = Merge-Settings $null @{ sort = '名字优先'; show_friends = $false }
Check 'settings from old state.json' ($legacy['sort'] -eq 'name' -and $legacy['show_friends'] -eq $false) "got=$($legacy['sort'])"

# Inline dial rows: the host re-runs the script as "<key> <value>"; the key must be one of the plugin's
# settings and the value normalised into what the view code expects.
# Portside marks a plugin Dials if any output row has "type"; Dials plugins are forced to dock/card/app
# and lose the window-list (list) place. No view may emit a typed row any more.
Check 'no dial helper left in main.ps1' ($null -eq (Get-Command Row-Dial -ErrorAction SilentlyContinue))
$pjson = Get-Content (Join-Path $Root 'plugin.json') -Raw -Encoding UTF8 | ConvertFrom-Json
$dialKeysInDoc = @($pjson.settings | ForEach-Object { $_.key })
Check 'dial keys all declared in plugin.json' (@($dialKeysInDoc | Where-Object { $_ -notin @('seen','sort','friend_limit','friend_limit_input','color_mode','show_friends','show_games','focus_window','account_action') }).Count -eq 0) "missing=$(@($dialKeysInDoc | Where-Object { $_ -notin @('seen','sort','friend_limit','friend_limit_input','color_mode','show_friends','show_games','focus_window','account_action') }) -join ',')"

# EdgeDock resolves a row's icon relative to the plugin folder (Plugins.cs Inside(dir, name)).
$ri = Row 'x' 's' 'green.png'
Check 'row icon is a path inside the plugin folder' ($ri.icon -eq 'icons/green.png') "got=[$($ri.icon)]"
$ri2 = Row 'x' 's' 'no-such-icon.png'
Check 'row icon missing -> no icon field' (-not $ri2.icon) "got=[$($ri2.icon)]"

$names = [hashtable]::new()
$run = @(Get-RunningGames)
Check 'running games: no stale entry without a process' ($run.Count -eq 0) "got $($run.Count): $($run | ForEach-Object { $_.Name })"

# --- status mapping -----------------------------------------------------------
Check 'status: offline' ((Status-Key ([pscustomobject]@{ personastate = 0 })) -eq 'gray')
Check 'status: online' ((Status-Key ([pscustomobject]@{ personastate = 1 })) -eq 'green')
Check 'status: in game' ((Status-Key ([pscustomobject]@{ personastate = 1; gameid = '730' })) -eq 'lgreen')
Check 'status: busy' ((Status-Key ([pscustomobject]@{ personastate = 2 })) -eq 'red')
Check 'status: away' ((Status-Key ([pscustomobject]@{ personastate = 3 })) -eq 'yellow')
Check 'status: snooze' ((Status-Key ([pscustomobject]@{ personastate = 4 })) -eq 'yellow')
Check 'status text: in game' ((Status-Text ([pscustomobject]@{ personastate = 1; gameid = '730' })) -eq '游戏中')
$pt0 = Playing-Text ([pscustomobject]@{ gameid = '730'; gameextrainfo = 'CS2' })
Check 'playing text: from gameextrainfo' ($pt0 -eq 'CS2') ("got=[$pt0]")
$pt = Playing-Text ([pscustomobject]@{ gameid = '730' })
Check 'playing text: from installed name' ($pt -eq 'Counter-Strike 2') ("got=[$pt]")
Check 'ago: minutes' ((Ago ([long][DateTimeOffset]::UtcNow.AddMinutes(-5).ToUnixTimeSeconds())) -eq '5 分钟前')

# --- OAuth callback save ------------------------------------------------------
# listener.ps1 is a long running process; run it briefly in the background and hit its callback.
$port = 27971
$lp = Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $Root 'listener.ps1'),
    '-Port', "$port", '-DataDir', $env:PORTSIDE_DATA)
Start-Sleep -Milliseconds 1500
try {
    $u = "http://127.0.0.1:$port/callback?openid.mode=id_res&openid.claimed_id=https://steamcommunity.com/openid/id/76561198000000001"
    $r = Invoke-WebRequest -Uri $u -UseBasicParsing -TimeoutSec 8
    Check 'listener: answers the browser' ($r.StatusCode -eq 200)
    $acc = [IO.File]::ReadAllText((Join-Path $env:PORTSIDE_DATA 'account.json')) | ConvertFrom-Json
    Check 'listener: steamid saved' ($acc.steamid -eq '76561198000000001')
} catch { Check 'listener: callback handled' $false $_.Exception.Message }
finally { try { Stop-Process -Id $lp.Id -Force -ErrorAction SilentlyContinue } catch { } }

Write-Host ""
Write-Host "$pass passed, $fail failed"
if ($fail -gt 0) { exit 1 }
