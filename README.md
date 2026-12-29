# SteamDock

EdgeDock / Portside 的 Steam 插件：一个「格子」里看两件事。

- **本机正在玩的游戏** —— 直接读 Steam 客户端在本机写的安装清单，不联网也能认出来；点一下把游戏窗口
  切到最前面（窗口关着就回到 Steam）。
- **好友** —— 在线 / 游戏中 / 离开 / 请勿打扰 / 离线 / 私密，一行一个，用带颜色的圆点区分；
  点好友打开 Steam 好友聊天窗口。

| 圆点 | 状态 |
| --- | --- |
| 亮绿 | 游戏中 |
| 绿 | 在线 |
| 黄 | 离开 / 离开回来 |
| 红 | 请勿打扰 |
| 灰 | 离线（括号里是多久前在线） |
| 紫 | 资料私密 |
| 蓝 | 本机正在运行的游戏 |

再加一个自己的**设置视图**：好友列表开关、只显示在线、排序、本机游戏开关、点击行为、账号连接与断开。

## 安装

1. 下载 Releases 里的 `steamdock.zip`，在 EdgeDock 的「设置 → 插件 → 从压缩包安装…」里选中它；
   或者把整个 `steamdock` 文件夹放进插件文件夹（设置 → 插件 → 打开插件文件夹）。
2. 回到「设置 → 插件」，点「重新读取」，打开 **SteamDock**。
3. 打开后第一行是入口：`本机游戏` / `好友` / `设置`。点进去就是对应的列表，设置里改完立即生效。

`plugin.json` 的 `refresh` 是 60 秒；面板收起时不运行，展开时会重新跑一次。

## 要准备什么

| 功能 | 需要 | 说明 |
| --- | --- | --- |
| 本机游戏 | 无 | 读 `Steam\steamapps\appmanifest_*.acf`、`libraryfolders.vdf`、`loginusers.vdf`。Steam 装在别的盘也能找到。 |
| 好友列表 | **Steam Web API Key** | 到 <https://steamcommunity.com/dev/apikey> 申请一个，粘贴到插件文件夹的 `secrets.json`。 |
| 好友列表 | SteamID | 自动取 `loginusers.vdf` 里最近使用的账号；也可以在设置里点「连接 Steam 账号」用浏览器登录一次。 |

### 为什么需要 Web API Key

好友数据只有 Steam Web API 提供。Steam 的 Web API 要求每个调用方带一个 key，这是 Steam 的规则，不是
插件能绕过的；key 是免费的，一个人申请一次就够。插件不会把 key 写到 `plugin.json` 或界面上。

`secrets.json` 是**你自己**在本机建的文件，不在仓库里也不在 Release 压缩包里。建好以后
（`{"api_key": "你的 32 位 Key"}`）放进插件文件夹，然后回「设置 → 插件」重新打开一次插件——因为插件
文件一变 EdgeDock 就会停下它。

### 只想要本机游戏、不想连 Steam

在设置里关掉「显示好友列表」即可，本机游戏部分完全不联网。

## 数据放在哪

都写在 EdgeDock 给插件的数据目录（环境变量 `PORTSIDE_DATA`）：

| 文件 | 内容 |
| --- | --- |
| `state.json` | 当前视图与各项设置 |
| `account.json` | SteamID、API Key（来自 `secrets.json` 或登录） |
| `friends.json` | 好友 SteamID 列表（点「同步好友列表」后写入） |

## 点一下会发生什么

| 行 | 动作 |
| --- | --- |
| 正在运行的游戏（有窗口） | 把该窗口切到最前；找不到窗口就改用 `steam://rungameid/<id>` |
| 好友 | 打开 `steam://friends/message/<steamid>`，进入 Steam 好友聊天 |
| 设置里的开关 | 立即翻转并重画设置视图 |
| 「连接 Steam 账号」 | 在默认浏览器打开 Steam 登录页，回调写回 SteamID |

## 开发与测试

- `main.ps1` 是唯一入口，EdgeDock 用 `powershell.exe -File main.ps1 <参数>` 调用，一行参数就是一次「点击」。
- `win.ps1` 是窗口枚举/聚焦的 User32 封装（`Focus` 用 AttachThreadInput 兜底，非前台进程也能切窗口），`main.ps1 focus` 同步切窗口，`listener.ps1` 是登录回调。
- `icons/*.png` 是状态圆点，`icons.ps1` 可以重新生成。
- 语法与解析器测试：`powershell -ExecutionPolicy Bypass -File tests
un-tests.ps1`（不需要真的装 Steam，
  测试会自己造一棵假 Steam 目录）。

## 已知限制

- 好友数据来自 Steam Web API，**私密资料**的好友可能不返回「正在玩什么」，仍会显示在线状态。
- Steam 客户端对「正在运行」的标记（`StateFlags`）偶尔会滞后；插件额外检查进程/窗口，所以刚退出的游戏
  不会留在列表里，但一个只跑后台进程、没有窗口的游戏会显示「找不到窗口」。
- 非 Steam 游戏（Steam 里的「添加非 Steam 游戏」）会按进程名匹配，部分启动器代理启动的游戏可能匹配不到。
- 不修改 Steam 客户端本身，也不注入 DLL；所有数据都是只读的本地文件加官方 Web API。
