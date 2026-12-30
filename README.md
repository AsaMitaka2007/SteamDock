<div align="center">

<img src="icon.png" width="96" alt="SteamDock 图标" />

# SteamDock

<p><strong>你的 Steam 好友和正在玩的游戏，就贴在任务栏旁边。</strong></p>

<p>Portside（原名 EdgeDock）的 Steam 插件：在本机正在运行的 Steam 游戏和好友在线状态之间看一个列表。<br>点一下游戏跳到它的窗口，点一下好友打开 Steam 聊天。</p>

<p>
  <a href="https://github.com/AsaMitaka2007/SteamDock/releases/latest">下载 Release</a> ·
  <a href="https://github.com/AsaMitaka2007/SteamDock/issues">反馈 Issue</a> ·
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

## 功能

- **本机正在玩的游戏** —— 直接读 Steam 客户端在本机写的安装清单（`appmanifest_*.acf`、`libraryfolders.vdf`、`loginusers.vdf`），不联网也能认出正在运行的游戏；点一下把游戏窗口切到最前面（窗口关着就交给 Steam 打开）。
- **好友列表** —— 在线 / 游戏中 / 离开 / 请勿打扰 / 离线 / 私密，一行一个，圆点和整行文字都按状态着色（游戏中浅绿、在线浅蓝、离线灰）；点好友打开 Steam 好友聊天窗口。
- **原生设置页** —— 显示好友列表、显示好友（全部 / 只在线 / 只游戏中）、好友排序（状态优先 / 名字优先）、好友显示数量（滑块 1–200，或手输数字覆盖）、状态配色、显示本机游戏、点游戏时切到窗口、Steam 账号与同步（登录 / 断开 / 同步好友列表）。
- **放在哪里都行** —— 可以放在窗口列表里，也可以放到面板旁边的卡片或应用图标位置（由 EdgeDock 的「放在哪里」决定）。

## 状态圆点

| 圆点 | 状态 |
| --- | --- |
| 亮绿 | 游戏中 |
| 绿 | 在线 |
| 黄 | 离开 / 离开回来 |
| 红 | 请勿打扰 |
| 灰 | 离线（括号里是多久前在线） |
| 紫 | 资料私密 |
| 蓝 | 本机正在运行的游戏 |

「状态配色」关掉后所有好友都用灰点、文字回到主题默认色。行文字着色用的是 Portside 2.12 的 `color` / `title_color` / `sub_color` 字段（`plugin.json` 已写 `needs: "2.12"`）。

## 安装

从 [Releases](https://github.com/AsaMitaka2007/SteamDock/releases/latest) 下载 `steamdock.zip`。

1. 打开 EdgeDock 的「设置 → 插件 → 从压缩包安装…」，选中 `steamdock.zip`；
   或者把整个 `steamdock` 文件夹放进插件文件夹（「设置 → 插件 → 打开插件文件夹」）。
2. 回到「设置 → 插件」，点「重新读取」，打开 **SteamDock**。
3. 打开后第一行是入口：`本机游戏` / `好友`。功能开关、好友显示数量、账号操作都在 EdgeDock 的「设置 → 插件 → SteamDock · 设置」里，改完插件会立刻重新运行。

`plugin.json` 的 `refresh` 是 60 秒；面板收起时不运行，展开时会重新跑一次。

## 要准备什么

| 功能 | 需要 | 说明 |
| --- | --- | --- |
| 本机游戏 | 无 | 读 `Steam\steamapps\appmanifest_*.acf`、`libraryfolders.vdf`、`loginusers.vdf`。Steam 装在别的盘也能找到。 |
| 好友列表 | **Steam Web API Key** | 到 <https://steamcommunity.com/dev/apikey> 申请一个，粘贴到插件文件夹的 `secrets.json`。 |
| 好友列表 | SteamID | 自动取 `loginusers.vdf` 里最近使用的账号；也可以在设置里选「登录 Steam」用浏览器登录一次。 |

### 为什么需要 Web API Key

好友数据只有 Steam Web API 提供。Steam 的 Web API 要求每个调用方带一个 key，这是 Steam 的规则，不是插件能绕过的；key 是免费的，一个人申请一次就够。插件不会把 key 写到 `plugin.json` 或界面上。

`secrets.json` 是**你自己**在本机建的文件，不在仓库里也不在 Release 压缩包里。建好以后（`{"api_key": "你的 32 位 Key"}`）放进插件文件夹，然后回「设置 → 插件」重新打开一次插件——因为插件文件一变 EdgeDock 就会停下它。

只想要本机游戏、不想连 Steam：在 EdgeDock 的「设置 → 插件 → SteamDock · 设置」里关掉「显示好友列表」即可，本机游戏部分完全不联网。

## 数据放在哪

都写在 EdgeDock 给插件的数据目录（环境变量 `PORTSIDE_DATA`）：

| 文件 | 内容 |
| --- | --- |
| `state.json` | 当前视图（旧版 EdgeDock 下还有开关设置） |
| `account.json` | SteamID、API Key（来自 `secrets.json` 或登录） |
| `friends.json` | 好友 SteamID 列表（点「同步好友列表」后写入） |

## 点一下会发生什么

| 行 | 动作 |
| --- | --- |
| 正在运行的游戏（有窗口） | 把该窗口切到最前；找不到窗口时按进程 ID 再找一次 |
| 好友 | 打开 `steam://friends/message/<steamid>`，进入 Steam 好友聊天 |
| 「点游戏时切到窗口」关闭时 | 用 `steam://rungameid/<id>` 交给 Steam 打开 |
| EdgeDock 插件设置里的开关 / 排序 | 由 EdgeDock 保存并通过 `PORTSIDE_SETTINGS` 传给插件，立即重画 |
| 「连接 Steam 账号」 | 在默认浏览器打开 Steam 登录页，回调写回 SteamID |

## 开发与测试

- `main.ps1` 是唯一入口，EdgeDock 用 `powershell.exe -File main.ps1 <参数>` 调用，一行参数就是一次「点击」。
- 原生设置：`plugin.json` 的 `settings` 数组（switch / choice / number / text 等），值在环境变量 `PORTSIDE_SETTINGS` 里以 JSON 传入；没有这个变量时回落到 `state.json` 和插件自己的开关视图（旧版 EdgeDock）。
- `win.ps1` 是窗口枚举/聚焦的 User32 封装（`Focus` 用 AttachThreadInput 兜底，非前台进程也能切窗口），`main.ps1 focus` 同步切窗口，`listener.ps1` 是登录回调。
- `icons/*.png` 是状态圆点，`icons.ps1` 可以重新生成。
- 语法与解析器测试：`powershell -ExecutionPolicy Bypass -File tests\run-tests.ps1`（不需要真的装 Steam，测试会自己造一棵假 Steam 目录）。

## 已知限制

- 好友数据来自 Steam Web API，**私密资料**的好友可能不返回「正在玩什么」，仍会显示在线状态。
- Steam 客户端对「正在运行」的标记（`StateFlags`）偶尔会滞后；插件额外检查进程/窗口，所以刚退出的游戏不会留在列表里，但一个只跑后台进程、没有窗口的游戏会显示「窗口在后台」。
- 非 Steam 游戏（Steam 里的「添加非 Steam 游戏」）会按进程名匹配，部分启动器代理启动的游戏可能匹配不到。
- 不修改 Steam 客户端本身，也不注入 DLL；所有数据都是只读的本地文件加官方 Web API。
- Portside 设置页的数字滑块（Range 控件）只有滑块和只读数字，不能直接键入数字；所以多了一个「好友显示数量（手输）」文本框，填 1–200 的整数会覆盖滑块值并立即同步。
- 面板里不输出行内控件（滑块/开关/下拉）：Portside 只要看到任何一行带 `type` 就会把这个插件当成「有控件的插件」，强制放到卡片或应用图标位置，窗口列表（list）会从「放在哪里」里消失。所以 SteamDock 的行全是普通行，可调项都在「设置 → 插件 → SteamDock · 设置」里。

## 反馈和许可证

欢迎通过 [Issues](https://github.com/AsaMitaka2007/SteamDock/issues) 提交问题，请附上系统版本和复现步骤。程序源码采用 MIT 许可证（见 [LICENSE](LICENSE)）。数据来自 Steam 官方 Web API，不修改 Steam 客户端，也不注入 DLL。
