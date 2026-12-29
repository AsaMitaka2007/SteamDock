# Receives the redirect from Steam's OpenID sign in and saves who signed in.
#
# Steam sign in (OpenID 2.0) is the only way a program can learn a user's SteamID64 without a Web API
# key. main.ps1 opens https://steamcommunity.com/openid/login in the default browser with a return URL
# pointing at this listener; after the user signs in, the browser is sent back here with
#   ?openid.mode=id_res&openid.claimed_id=https://steamcommunity.com/openid/id/<steamid64>
# This script answers the browser with a small "you can close this tab" page, writes account.json and
# exits. It listens on 127.0.0.1 only and ignores everything that is not a Steam callback.
param([int]$Port = 27961, [string]$DataDir = '')
$ErrorActionPreference = 'Stop'
if (-not $DataDir) { $DataDir = if ($env:PORTSIDE_DATA) { $env:PORTSIDE_DATA } else { Join-Path $env:TEMP 'steamdock' } }
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null

$deadline = (Get-Date).AddMinutes(5)
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://127.0.0.1:$Port/")
try { $listener.Start() } catch { exit 1 }

$ok = $false
while (-not $ok -and (Get-Date) -lt $deadline) {
    $ctxTask = $listener.GetContextAsync()
    while (-not $ctxTask.IsCompleted) {
        if ((Get-Date) -gt $deadline) { break }
        Start-Sleep -Milliseconds 150
    }
    if (-not $ctxTask.IsCompleted) { break }
    $ctx = $ctxTask.Result
    $req = $ctx.Request; $resp = $ctx.Response
    $path = $req.Url.AbsolutePath
    $q = $req.QueryString

    $html = '<!doctype html><meta charset="utf-8"><title>SteamDock</title><body style="font-family:Segoe UI,sans-serif;background:#171a21;color:#c7d5e0;display:flex;align-items:center;justify-content:center;height:100vh;margin:0"><div style="text-align:center"><h2>SteamDock</h2><p>{0}</p></div></body>'
    $body = ''

    if ($path -eq '/callback' -and $q['openid.mode'] -eq 'id_res') {
        $claimed = $q['openid.claimed_id']
        $m = [regex]::Match([string]$claimed, '/id/(\d{17})')
        if ($m.Success) {
            $id = $m.Groups[1].Value
            $acct = @{}
            $af = Join-Path $DataDir 'account.json'
            if (Test-Path $af) {
                try {
                    $o = [IO.File]::ReadAllText($af) | ConvertFrom-Json
                    if ($o) { foreach ($p in $o.PSObject.Properties) { $acct[$p.Name] = $p.Value } }
                } catch { }
            }
            $acct['steamid'] = $id
            $acct['signed_in_at'] = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
            # persona name and the friend list are filled by main.ps1 on the next draw: it has the key
            [IO.File]::WriteAllText($af, ($acct | ConvertTo-Json -Depth 4), (New-Object Text.UTF8Encoding $false))
            $body = ($html -f '已登录，可以关掉这个页面了。回到 EdgeDock 就能看到好友。')
            $ok = $true
        } else {
            $body = ($html -f 'Steam 返回的登录信息里没有 SteamID。')
        }
    } elseif ($path -eq '/cancel') {
        $body = ($html -f '已取消登录。')
        $ok = $true
    } else {
        $body = ($html -f '等待 Steam 登录…')
    }

    $bytes = [Text.Encoding]::UTF8.GetBytes($body)
    $resp.ContentType = 'text/html; charset=utf-8'
    $resp.ContentLength64 = $bytes.Length
    try { $resp.OutputStream.Write($bytes, 0, $bytes.Length); $resp.Close() } catch { }
}
try { $listener.Stop(); $listener.Close() } catch { }
