# PowerConsole · Windows 电源方案一键切换

> 一个单文件依赖为零的 PowerShell 小工具：把「游戏 / 办公 / 省电」三套电源参数做成一键切换，避免每次去控制面板翻二十几项设置。

![界面截图（左：浅色 / 右：深色）](docs/screenshot.png)

Windows 自带的电源计划只有「平衡 / 高性能 / 节能」，但真正影响体验的参数散落在 **20 多个子项**里（CPU 上下限、能效偏好 EPP、屏幕与休眠超时、硬盘停转、无线与 PCIe 省电、合盖动作、电池关键动作……）。改一次要找半天，改完还记不住。

PowerConsole 把三档常用组合固化下来，点一下即可切换；每档的数值都放在 `config/modes.json`，想调就改这个文件。

---

## 三档做了什么

| | 游戏 | 办公 | 省电 |
|---|---|---|---|
| 设计目标 | 不降频、不被打断 | 够快但安静 | 拔电时尽量久 |
| CPU 最低 / 最高（插电） | 20% / 100% | 20% / 100% | 默认 / 80% |
| CPU 最低 / 最高（电池） | 20% / 100% | 20% / 100% | 默认 / 60% |
| 性能提升模式 | 主动 | 已启用 | 禁用 |
| 能效偏好 EPP | 0（性能优先） | 33 / 50（与平衡档一致） | 不设 |
| 关屏（插电 / 电池） | 从不 / 5 分钟 | 15 / 10 分钟 | 10 / 3 分钟 |
| 睡眠（插电 / 电池） | 从不 / 15 分钟 | 30 / 15 分钟 | 30 / 15 分钟 |
| 硬盘关闭 | 从不 | 插电从不 / 电池 20 分钟 | 15 / 10 分钟 |
| 无线省电 | 插电不限 / 电池中等 | 同左 | 插电中等 / 电池最省 |
| 亮度（插电 / 电池） | 100 / 70 | 100 / 70 | 75 / 60 |
| 唤醒定时器 | 系统默认 | 系统默认 | 禁用 |
| 休眠（电池） | 关 | 关 | 睡 1 小时后转休眠 |
| 合盖 | 插电不动作 / 电池睡眠 | 同左 | 同左 |
| OEM 项（可选） | 显卡策略=最高性能、联想策略=High | 显卡策略=平衡 | 显卡策略=最长续航、联想策略=省电 |

> 「插电 / 电池」是分开存的——笔记本拔电后会自动切到电池那套，不会像很多"性能模式"那样拔了电继续满功率把电池抽干。

---

## 下载安装

**要求**：Windows 10 / 11，Windows PowerShell 5.1（系统自带）。**不需要管理员权限**，不需要安装任何模块。

### 方式一：安装包（推荐）

1. 到 [Releases](https://github.com/pjyayl/power-console/releases/latest) 下载 `power-console-8.1.1.zip`
2. 解压到任意目录
3. 在解压目录打开 PowerShell，执行：

```powershell
powershell -ExecutionPolicy Bypass -File .\Install.ps1
```

它会做三件事：把程序装到 `%LOCALAPPDATA%\PowerConsole`、在桌面建带图标的快捷方式、清掉安装时带的临时文件。

加 `-StartMenu` 同时建开始菜单项；加 `-NoShortcut` 只装不建快捷方式。

卸载：

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\PowerConsole\Uninstall.ps1"
```

> 卸载只删程序与快捷方式，**不会**删你已经创建的三个电源方案（需要的话 `powercfg /delete <GUID>` 自己删）。

### 方式二：绿色使用

解压后直接双击 `Start-PowerConsole.ps1`，不安装、不写注册表快捷方式。

### 方式三：从源码

```powershell
git clone https://github.com/pjyayl/power-console.git
cd power-console
powershell -ExecutionPolicy Bypass -File .\PowerConsole.ps1
```

首次切换会在系统里创建三个自定义电源方案：`PowerConsole·Game` / `PowerConsole·Work` / `PowerConsole·Saver`。它们是内置「高性能 / 节能」的独立副本，**不会修改系统自带的平衡、高性能、节能方案**。

想放桌面：运行 `Create-Shortcut.ps1` 会在桌面生成带图标的快捷方式。

---

## 进程优先级与核心分配

电源方案管的是「整套系统怎么省电」，但同一个方案里**哪个程序能多拿 CPU** 是另一回事。这一页把某个程序的优先级和 CPU 核心固定下来，规则存在 `config/process-rules.json`，按 exe 名匹配（程序升级换路径也认）。

- **优先级**：低 / 低于正常 / 正常 / 高于正常 / 高 / 实时。前台游戏设「高」，后台下载、同步、录屏压到「低于正常」。
- **核心分配**：全部核心 / 性能核 / 能效核 / 自定义编号（如 `0-3,8,10-11`）。混合架构（Intel 12 代以后、部分 AMD）会按系统标记自动分出性能核与能效核，把后台程序赶到能效核上，前台程序独享性能核。
- **不误伤系统**：`csrss`、`lsass`、`svchost`、`dwm` 等关键进程不出现在列表里，也不允许设置。
- **可还原**：第一次改某个程序前会记录它原来的优先级与亲和性，点「还原上次设置」一键退回。

改动只作用于正在运行的实例；程序重启后点「全部应用」重新套一遍（用下面的自动切换守护则会在它启动时自动套）。

## 自动切换

按条件自动切模式，规则在 `config/auto-rules.json`：

| 条件 | 举例 |
|---|---|
| 插电 / 电池 | 插电 → 游戏模式，电池 → 省电模式 |
| 指定程序在前台 | 启动 `cs2.exe` → 游戏模式，退出后回落到插电/电池规则 |
| 空闲 | 10 分钟无操作 → 省电模式 |

点「启动守护」后，后台常驻一个小进程（托盘图标，内存约 30 MB），关掉控制台也继续工作；勾选「开机自动启动守护」随系统启动。托盘菜单可以暂停、打开控制台、退出。

只有**触发条件变化**时才切换，不会每 3 秒重写注册表；你手动切了模式，只要条件没变就不会被立刻改回去。

---

## 命令行用法（可做快捷键 / 计划任务）

```powershell
.\PowerConsole.ps1                 # 打开界面
.\PowerConsole.ps1 -Mode game      # 直接切游戏（不弹窗）
.\PowerConsole.ps1 -Mode ai        # 办公
.\PowerConsole.ps1 -Mode saver     # 省电
.\PowerConsole.ps1 -Mode balanced  # 回到系统平衡
.\PowerConsole.ps1 -Status         # 看当前方案
.\PowerConsole.ps1 -Verify         # 自检：按 modes.json 核对注册表实际值
.\PowerConsole.ps1 -ProcList       # 列出进程规则与当前生效状态
.\PowerConsole.ps1 -ProcApply      # 把所有进程规则重新套一遍（可放开机任务）
.\PowerConsole.ps1 -AutoStatus     # 看自动切换规则与后台守护状态
.\PowerConsole.ps1 -AutoDaemon     # 前台启动自动切换守护（一般由界面/开机项拉起）
```

`-Status` 输出示例：

```
PowerConsole 8.1.1   标准用户 · 笔记本
当前方案 : PowerConsole·Game
方案 GUID: 4e556c7b-...
对应模式 : 游戏模式
  游戏模式       已创建  4e556c7b-...
  办公模式       已创建  f1983ea4-...
  省电模式       已创建  be362fbd-...
```

`-Verify` 会逐项比对 json 与注册表，改完参数用它确认真的写进去了：

```
自检：按 config/modes.json 逐项核对注册表实际值
== 游戏模式 ==
== 办公模式 ==
== 省电模式 ==
合计 通过=77  不符=0
```

---

## 自定义：改 `config/modes.json`

```json
"game": {
  "label": "游戏模式",
  "schemeName": "PowerConsole·Game",
  "baseScheme": "highperf",
  "ac": { "PROC.MIN": 20, "PROC.MAX": 100, "PROC.BOOST": 2, "PROC.EPP": 0 },
  "dc": { "PROC.MIN": 20, "PROC.MAX": 100, "PROC.BOOST": 2 }
}
```

- `ac` = 插电，`dc` = 电池，两侧可以完全不同；**某一侧不写就不动它**。
- 单位：超时类都是**秒**（0 = 从不）；比例类 0–100。
- `baseScheme`：从哪个内置方案复制（`highperf` / `balanced` / `powersaver`）。
- 加了新键但代码里没对应 GUID 时，日志会提示「未知配置项」并跳过，不会崩。

常用键（完整映射见 `src/20-Power.ps1` 末尾的 `$PWR_MAP`）：

| 键 | 含义 | 取值 |
|---|---|---|
| `PROC.MIN` / `PROC.MAX` | 处理器最低 / 最高状态 | 0–100 |
| `PROC.BOOST` | 性能提升模式 | 0 禁用 / 1 已启用 / 2 主动 / 3 高效启用 |
| `PROC.EPP` | 能效偏好 | 0 最重性能 … 100 最省电 |
| `VIDEO.TIMEOUT` / `VIDEO.BRIGHTNESS` | 关屏超时 / 亮度 | 秒 / 0–100 |
| `SLEEP.TIMEOUT` / `SLEEP.HIBERNATE` | 睡眠 / 休眠超时 | 秒，0=从不 |
| `SLEEP.RTCWAKE` | 允许唤醒定时器 | 0 否 / 1 是 |
| `DISK.TIMEOUT` | 关闭硬盘 | 秒，0=从不 |
| `WIRELESS.POWER` | 无线适配器省电 | 0 最高性能 … 3 最高省电 |
| `PCIE.ASPM` | PCIe 链路电源管理 | 0 关 / 1 中 / 2 最省 |
| `USB.SUSPEND` | USB 选择性暂停 | 0 禁用 / 1 启用 |
| `BUTTONS.LID` | 合盖动作 | 0 不操作 / 1 睡眠 / 2 休眠 / 3 关机 |
| `BATTERY.LOWLEVEL` / `BATTERY.LOWACTION` | 低电量阈值 / 动作 | % / 同合盖取值 |
| `DESKTOP.SLIDESHOW` | 桌面幻灯片 | 0 可用 / 1 暂停 |
| `MEDIA.VIDEOPLAYBACK` | 播放视频时 | 0 画质 / 1 均衡 / 2 省电 |
| `OEM.INTEL_GFX` | Intel 显卡电源策略 | 0 最长续航 / 1 平衡 / 2 最高性能 |
| `OEM.LENOVO_PM_EVENT` | 联想电源策略事件 | 0 未定义 / 1 High / 2 省电 |

OEM 两项放在 `oem` 段，并带 `requires`：`"intel-gpu"` 或 `"lenovo"`。在不符合的硬件上会自动跳过并写日志，不会生成无用键。

---

## 它做了什么、没做什么

**做**：读写 Windows 电源方案的注册表项（通过 `powercfg`）、`HKCU\Software\Microsoft\DirectX\UserGpuPreferences`（显卡首选项），以及进程的优先级与处理器亲和性（`OpenProcess` + `SetPriorityClass` / `SetProcessAffinityMask`）。

**没做**：不碰 GPU 功耗墙和风扇曲线——那由厂商工具（如联想 Vantage 的「野兽模式」）或 BIOS 决定。电源方案只能影响 CPU 调度与各类超时，改不了显卡能跑多少瓦。

另外提醒一句：Windows 11 的「设置 → 电源和电池 → 电源模式」是一个**叠加层**，如果你的叠加层选了「最佳能效」，本工具的三档效果都会打折。建议保持「平衡」。

### 已知限制

- 三个自定义方案在系统「电源选项」里是**隐藏**的（`powercfg /list` 也只列平衡），只能通过本工具或 `powercfg` 直接切换。这是刻意为之，避免误选。
- 需要 Windows PowerShell 5.1；PowerShell 7 下 `Add-Type -AssemblyName System.Windows.Forms` 需额外加载，未做适配。
- 界面文案目前为中文；英文界面见 roadmap。
- 部分设置（如现代待机的 S0 行为）由固件决定，电源方案改不了。
- 核心分配走 Windows 处理器亲和性，逻辑处理器超过 64 个的机型只覆盖第一组（消费级平台不受影响）。
- 「实时」优先级需要管理员权限，且可能饿死系统进程，不建议日常使用。改提权进程（以管理员身份运行的程序）需要本工具也以管理员身份启动。
- 进程改动不持久：程序重启后要重新应用，所以建议配合自动切换守护使用。

---

## 卸载 / 回滚

切回 `-Mode balanced` 后，删除三个方案即可：

```powershell
powercfg /delete <GUID>
```

GUID 用 `-Status` 查。本工具做的所有改动都只在这三个方案和显卡首选项注册表里，不写系统级策略。

---

## 目录结构

```
PowerConsole.ps1          入口：参数解析 + 模块加载 + 调度
Start-PowerConsole.ps1    静默启动器（隐藏窗口）
Create-Shortcut.ps1       生成桌面快捷方式（绿色使用时）
Install.ps1               安装到 %LOCALAPPDATA%\PowerConsole + 建快捷方式
Uninstall.ps1             卸载（保留已创建的电源方案）
src/
  00-Bootstrap.ps1        P/Invoke、DPI、路径、主题
  10-Storage.ps1          配置与日志读写、字体、绘图基础
  20-Power.ps1            日志、powercfg 封装、方案发现、GUID 映射表
  30-Modes.ps1            由 modes.json 驱动的模式应用器 + 安全基线
  40-Gpu.ps1              显卡首选项、备份/还原、显卡占用采集
  45-Process.ps1          进程优先级 / 核心分配（规则、备份、应用）
  50-Ui.ps1               自绘控件（图标、卡片、按钮、主题切换）
  55-UiProcess.ps1        进程管理窗口
  56-UiAuto.ps1           自动切换设置窗口
  60-Main.ps1             主窗口
  70-Cli.ps1              -Status / -Verify / -Mode / -Proc* / -Auto* 实现
  80-Auto.ps1             自动切换引擎 + 托盘守护
config/modes.json         三档全部参数（你要改的就是这个）
config/process-rules.json 进程优先级/核心规则（界面生成）
config/auto-rules.json    自动切换规则（界面生成）
tests/Run-Tests.ps1       静态检查 + 调用 -Verify
docs/DESIGN.md            设计取舍与踩过的坑
```

## 测试

```powershell
powershell -ExecutionPolicy Bypass -File .\tests\Run-Tests.ps1
```

包含：所有脚本语法解析、`modes.json` 合法性、`$PWR_MAP` 是否覆盖 json 里每个键，以及 `-Verify` 的实际读回比对（后者需要先至少切换过一次模式）。

## License

MIT
