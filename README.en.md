<div align="center">

<img src="icon.png" width="96" alt="SteamDock icon" />

# SteamDock

<p><strong>Your Steam friends, next to your taskbar.</strong></p>

<p>A Steam plugin for Portside (formerly EdgeDock): see what Steam games are running on this PC and who is online. Click a game to jump to its window, click a friend to open Steam chat.</p>

<p>
  <a href="https://github.com/AsaMitaka2007/SteamDock/releases/latest">Download release</a> ·
  <a href="https://github.com/AsaMitaka2007/SteamDock/issues">Report an issue</a> ·
  <a href="https://github.com/AsaMitaka2007/SteamDock/blob/main/README.md">中文</a> ·
  <a href="https://github.com/AsaMitaka2007/SteamDock/blob/main/README.en.md">English</a>
</p>

<p>
  <a href="https://github.com/AsaMitaka2007/SteamDock/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/AsaMitaka2007/SteamDock?label=version&amp;color=0078d4"></a>
  <a href="https://github.com/AsaMitaka2007/SteamDock/blob/main/plugin.json"><img alt="Portside 2.11+" src="https://img.shields.io/badge/Portside-2.11%2B-0078d4"></a>
  <a href="https://github.com/AsaMitaka2007/SteamDock/blob/main/main.ps1"><img alt="PowerShell" src="https://img.shields.io/badge/language-PowerShell-012456"></a>
  <a href="https://github.com/AsaMitaka2007/SteamDock/blob/main/plugin.json"><img alt="Windows x64" src="https://img.shields.io/badge/platform-Windows%20x64-0078d4"></a>
  <a href="LICENSE"><img alt="MIT license" src="https://img.shields.io/badge/license-MIT-16865c"></a>
</p>

</div>

---

## Features

- **Steam games running on this PC** — read directly from the Steam client's local install files (`appmanifest_*.acf`, `libraryfolders.vdf`, `loginusers.vdf`), so they show up without any network access. Click a game to bring its window to the front; if the window is gone, Steam opens it.
- **Friends list** — online / in game / away / do not disturb / offline / private, one row each, coloured dots and row text by state (in game light green, online light blue, offline grey). Click a friend to open Steam chat.
- **Native settings page** — show friends list, show friends (all / online only / in game only), sort (status first / name first), friend count (slider 1–200, or type a number to override), status colours, show local games, click-to-focus, Steam account & sync (login / sign out / sync friend list).
- **Place it anywhere** — works in the window list, or as a card next to the panel or an app icon tile (chosen in EdgeDock's "放在哪里").

## Status dots

| Dot | State |
| --- | --- |
| Bright green | In game |
| Green | Online |
| Yellow | Away / snooze |
| Red | Do not disturb |
| Grey | Offline (with time since last online) |
| Purple | Private profile |
| Blue | Running on this PC |

Turning off "Status colours" uses grey dots and the theme's default text colour for everyone. Row text colour comes from Portside 2.12's `color` / `title_color` / `sub_color` fields (`plugin.json` carries `needs: "2.12"`).

## Install

Download `steamdock.zip` from [Releases](https://github.com/AsaMitaka2007/SteamDock/releases/latest).

1. In EdgeDock open "设置 → 插件 → 从压缩包安装…" and pick `steamdock.zip`;
   or copy the `steamdock` folder into the plugin folder ("设置 → 插件 → 打开插件文件夹").
2. Back in "设置 → 插件" click "重新读取" and switch on **SteamDock**.
3. The first rows are the entries: `本机游戏` / `好友`. Toggles, friend count and account actions live in EdgeDock's "设置 → 插件 → SteamDock · 设置"; changing them re-runs the plugin at once.

`plugin.json` refreshes every 60 seconds; the plugin does not run while the panel is hidden, and runs once when it opens.

## What you need

| Feature | Needs | Notes |
| --- | --- | --- |
| Local games | Nothing | Reads `Steam\steamapps\appmanifest_*.acf`, `libraryfolders.vdf`, `loginusers.vdf`. Works when Steam is on another drive. |
| Friends list | **Steam Web API Key** | Get one at <https://steamcommunity.com/dev/apikey> and put it in `secrets.json` in the plugin folder. |
| Friends list | SteamID | Taken automatically from the most recent account in `loginusers.vdf`; or choose "登录 Steam" in settings to sign in once in the browser. |

### Why a Web API key is needed

Friend data is only available from the Steam Web API. Steam requires every caller to send a key — that is Steam's rule and a plugin cannot bypass it. The key is free and you only need one per person. The plugin never writes the key into `plugin.json` or the UI.

`secrets.json` is a file **you** create on your machine; it is not in the repository or the release zip. Create it (`{"api_key": "your 32-char key"}`), put it in the plugin folder, then reopen the plugin in "设置 → 插件" — EdgeDock stops a plugin whenever its files change.

Only want local games without Steam networking? Turn off "显示好友列表" in "设置 → 插件 → SteamDock · 设置"; the local-games part does not use the network at all.

## Where the data goes

Everything is stored in the data folder EdgeDock gives the plugin (environment variable `PORTSIDE_DATA`):

| File | Contents |
| --- | --- |
| `state.json` | Current view (plus the toggle settings on older EdgeDock) |
| `account.json` | SteamID and API key (from `secrets.json` or the sign-in flow) |
| `friends.json` | Friend SteamID list (written by "同步好友列表") |

## What a click does

| Row | Action |
| --- | --- |
| Running game (has a window) | Brings that window to the front; if not found, looks the process up again by PID |
| Friend | Opens `steam://friends/message/<steamid>` (Steam chat) |
| "点游戏时切到窗口" off | Hands `steam://rungameid/<id>` to Steam |
| Toggles / sort in EdgeDock's plugin settings | Saved by EdgeDock, passed in `PORTSIDE_SETTINGS`, redrawn at once |
| "登录 Steam" | Opens the Steam sign-in page in the default browser and saves the returned SteamID |

## Development and tests

- `main.ps1` is the single entry point. EdgeDock runs `powershell.exe -File main.ps1 <args>`; one argument set is one "click".
- Native settings: the `settings` array in `plugin.json` (switch / choice / number / text …); values arrive as JSON in `PORTSIDE_SETTINGS`. Without that variable the plugin falls back to `state.json` and its own switch view (older EdgeDock).
- `win.ps1` wraps User32 for window listing/focus (with an `AttachThreadInput` fallback so a non-foreground process can still focus a window); `main.ps1 focus` focuses synchronously; `listener.ps1` is the sign-in callback.
- `icons/*.png` are the status dots; `icons.ps1` regenerates them.
- Parser and syntax tests: `powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1` (needs no real Steam; the test builds a fake Steam tree).

## Known limits

- Friends whose profile is **private** may not report "in game"; they still show online state.
- Steam's own "running" flag (`StateFlags`) sometimes lags; the plugin also checks processes/windows, so a game that just exited drops out, but a game with only a background process and no window shows "窗口在后台".
- Non-Steam games ("添加非 Steam 游戏") match by process name; some launcher-proxied games may not be found.
- The plugin does not modify the Steam client or inject DLLs; all data is read-only local files plus the official Web API.
- EdgeDock's number slider (Range) is a slider plus a read-only number; it cannot be typed into. That is why there is a "好友显示数量（手输）" text field: an integer 1–200 overrides the slider and takes effect at once.
- No inline controls (sliders/switches/dropdowns) are emitted in panel rows: EdgeDock treats any plugin that outputs a row with `type` as a "dials" plugin and forces it to the card/app places, hiding the window-list place ("list") from "放在哪里". All SteamDock rows are plain; all adjustments live in "设置 → 插件 → SteamDock · 设置".

## Feedback and licence

Please report problems via [Issues](https://github.com/AsaMitaka2007/SteamDock/issues) with your OS version and steps to reproduce. Released under the MIT licence (see [LICENSE](LICENSE)). Data comes from the official Steam Web API, and the plugin does not modify the Steam client or inject DLLs.
