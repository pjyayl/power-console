# 设计取舍与踩过的坑

这份文档记录"为什么这么写"。改代码前先看这里，能省掉重复踩坑。

## 1. 为什么用「复制三个自定义方案」而不是直接改内置方案

内置的平衡 / 高性能 / 节能是系统资产，直接改会污染用户的系统设置，也无法一键还原。做法是 `powercfg /duplicatescheme` 复制一份，改名成 `PowerConsole·Game/Work/Saver`，只改副本。

副作用：这三个方案在「电源选项」界面里是隐藏的（本机实测 `powercfg /list` 也只列平衡），只能通过本工具或 `powercfg` 直接切换。这是可接受的——反而避免误选。

## 2. `duplicatescheme` 不会复制"与默认值相同"的设置

复制出来的方案里，很多键**根本不存在**（合盖动作、电源按钮、关键电量、亮度、休眠超时……），运行时由 Windows 默认值兜底，行为不可预期。

所以 `Set-ModeSafety` 每次切换都显式写一遍合盖 / 电源键 / 睡眠键 / 关键电量，让行为确定可查。

判断一个方案"到底设了什么"必须查注册表键是否存在，不能只看 `powercfg /q` —— **缺键时它照样会显示一个数字，那是默认值不是存储值**。

## 3. 「最低处理器状态 100%」是伪优化

本机实测（Ultra 9 285H，插电，单线程定负载 6 秒，各 3 次）：

| 设置 | 迭代数（百万） | 均值 |
|---|---|---|
| MIN=100% | 62.9 / 59.9 / 63.0 | ~61.9 |
| MIN=20% | 59.7 / 62.8 / 60.6 | ~61.0 |

差异 1.5%，落在自身波动内；反序复测同结论。`PROCTHROTTLEMIN` 只抬高**空闲时的频率下限**，不影响负载上限，代价是常驻高频、发热与风扇。

性能应该由 `MAX=100 + 性能提升 + EPP=0` 保证，而不是把下限顶满。

## 4. EPP 才是现代 CPU 上"要性能"的真旋钮

`PROC.EPP`（能效偏好）0 = 最重性能，100 = 最省电。内置平衡档在本机是 33（插电）/ 50（电池）。

- 游戏档：AC 用 0
- 办公档：用 33 / 50（等价于"交给 Windows 自适应"）
- 省电档：不写，走方案默认

注意：Windows 没有"删除某项设置"的公开命令，标准用户也无法直接删注册表值（`Remove-ItemProperty` 会报 SecurityException），所以"不设"只能用"写入平衡档的等效值"来实现。

## 5. OEM 设置不能无条件写

`Intel(R) 显卡电源策略` 和 `Lenovo 电源策略事件` 只存在于对应硬件的机器上。无条件写会在别家机器上生成一堆死键。

`modes.json` 的 `oem` 段带 `requires` 字段（`intel-gpu` / `lenovo`），由 `Get-HardwareProfile` 判断，不符合就跳过并写日志。

## 6. 显卡首选项的注册表位置

正确路径是 `HKCU\Software\Microsoft\DirectX\UserGpuPreferences`，**没有 `Windows` 这一层**。多写一层 `\Windows\` 时 Windows 从不读取那个键，于是"设置成功"其实完全无效（读也读不到，界面永远显示系统默认）。

改相关代码前先用 `reg query` 确认键存在。

另外 `GpuPreference` 与 `AppStatus` 是同一段字符串里的两个字段，改写时要保留不认识的字段，不能整段覆盖。

## 7. `.ps1` 必须带 UTF-8 BOM

Windows PowerShell 5.1 对**无 BOM** 的文件按系统 ANSI（中文系统是 GBK）解码。脚本里只要有中文，提示和报错就会变成乱码。本仓库所有 `.ps1` 都是 UTF-8 with BOM + CRLF。

## 8. `powercfg /list` 不可信

它只列"界面上可见"的方案。判断方案是否存在要读注册表 `HKLM\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes` 下的 GUID 子键。

## 9. 验证方法：只认外部真值

程序写的和程序读的是同一个键时，"界面上显示成功"不构成证据。`-Verify` 用的是**独立的读取路径**（直接读注册表值与 modes.json 比对），这样自检才有意义。

`tests/Run-Tests.ps1` 再做一层静态检查（语法、键覆盖），防止改 json 时漏掉 GUID 映射。

## 10. 不要只抽单个函数做"无害验证"

带副作用的脚本里，主函数依赖一堆辅助函数。只把主函数抽出来跑，会触发"找不到目标就重建"的分支，可能删掉用户已有的方案。要函数级验证就抽全依赖闭包并把写操作桩掉，或者直接走真实 GUI/CLI 路径。

## 11. 进程优先级用亲和性掩码，不用 CPU Sets

`SetProcessDefaultCpuSets`（Win10 1709+）比亲和性更灵活，能跨 processor group，但要先用 `GetSystemCpuSetInformation` 把 system CPU set ID 映射回逻辑核编号，实现量翻倍，还得处理"进程已用 CPU Sets 时亲和性被忽略"的优先关系。

`SetProcessAffinityMask` 是老 API，效果对大多数进程一致（线程只能跑在掩码内的核上），而且设完能直接 `GetProcessAffinityMask` 读回来验证——这比"相信 API 返回值"可靠。

已知边界：掩码是 64 位，逻辑处理器超过 64 的机型只能覆盖 group 0。消费级平台不受影响，文档里写清楚。

## 12. 性能核 / 能效核不写死核号

混合架构的核编号随机型变。同样是 Ultra 9 285H，不同 BIOS 下 P 核未必是 0–5 号。

做法是 `GetLogicalProcessorInformationEx(RelationProcessorCore)` 逐核读 `EfficiencyClass`，按 class 分组：class 最小的组是性能核，更大的组是能效核 / 低功耗核。本机实测 16 个逻辑处理器分成 10 + 6 两组（class 0 / class 1），和厂商标称的 6P+8E+2LP 对不上——所以 UI 只显示"系统标记的 N 核 + 核号"，不写"P 核 / E 核"这种容易被当真的事实断言。

副作用：非混合架构（AMD 全系、Intel 11 代及以前）只有一个 class，界面就只剩"全部核心"，自定义编号仍然可用。

结构体偏移踩过一次坑：`SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX` 的 `Relationship` 和 `Size` 都是 4 字节（`DWORD`），不是 2 字节；按 `WORD` 读会让 `Size` 变成 0，循环第一轮就 `break`，返回空集合而不报错——表现是"混合架构却分不出性能核"。写 P/Invoke 前先把缓冲区头几十字节打出来对一遍。

## 13. 规则按 exe 名匹配，不按完整路径

程序升级经常换目录（`AppData/Local/Programs/<app>/app-1.2.3/`、Steam 库迁移），按完整路径存的规则升级后全部失效。

代价是同名 exe 在不同路径会被一起改（比如两个不同版本的同名程序）。同名通常就是同一程序的多实例，可以接受；界面上把路径显示出来，用户能自己判断。

## 14. 自动切换用轮询，不用 SystemEvents

`Microsoft.Win32.SystemEvents::PowerModeChanged` 要消息循环配合 `Register-ObjectEvent` 队列，在无窗体的守护进程里还得额外 pump 事件，出错时静默不触发。

改成 3 秒轮询：`GetSystemPowerStatus` 读电源线状态、`GetLastInputInfo` 算空闲、`GetForegroundWindow` 取前台 exe。插拔电源本身是秒级需求，3 秒延迟无感；三个判断集中在同一个 tick 里，出问题只有一个地方要看。

代价是每 3 秒一次轻量 API 调用，实测 CPU 占用可忽略。

## 15. 守护进程独立于主界面

主窗口是 `ShowDialog()` 模态跑的，关窗脚本就结束。如果把托盘图标和定时器放在主窗口里，用户一关窗口自动切换就停了——而绝大多数时候用户根本不打开这个窗口。

所以守护是独立进程（`PowerConsole.ps1 -AutoDaemon`），自带 `NotifyIcon` 和 `Timer`，主界面只负责写规则 JSON；守护每个 tick 重新读文件，改完规则立刻生效，不用重启。

几个必须的细节：

- **单实例**用命名 Mutex `Local\PowerConsoleAutoDaemon`，`WaitOne(0)` 抢不到就自己退出，避免开机项和手动启动各跑一份。
- **停止用 flag 文件**，不杀进程：杀进程会留下写了一半的 state 文件，也来不及把托盘图标撤掉。
- 守护启动写 state 时要**保留旧的 `lastTrigger`**，否则一启动就把当前条件当成新事件，再切一次。

## 16. 触发去重：`key = 触发原因 + 目标模式`

每 3 秒评估一次，如果无条件应用，用户手动切了模式会在 3 秒内被改回去，注册表也被反复重写。

state 里记 `lastTrigger`（例如 `插电|game`、`前台 cs2.exe|game`），相同就跳过；只有"换了触发原因"或"目标模式变了"才动手。

副作用：手动切走再切回同一个模式，守护不会纠正。这个取舍是对的——自动逻辑不该跟人抢方向盘。

## 17. UI 验证分三层，缺一层就会漏

- **渲染层**：`PrintWindow` 抓窗口位图（被别的窗口遮挡也能抓到），确认布局、有没有滚动条、底部按钮在不在。
- **交互层**：在窗口内用 Timer 驱动控件——选中某行 → 改两个下拉 → `PerformClick()` 保存 → 把结果写文件，确认事件真的绑上了。
- **系统层**：另起一个靶子进程，设优先级/亲和性后回读 `GetPriorityClass` 和 `GetProcessAffinityMask`，确认值真的落到了内核对象上。

只做第一层，会把"控件画出来了但事件没绑"当成通过；只做第三层，会把"布局错乱/按钮被盖住"漏掉。三层都过才算完成。

截图还有个具体坑：内容比可视区高 2px 就会冒出滚动条，截出来的图不好看也不真实。截图时把窗口临时加高 10px 再抓，不要为此改布局代码。

## 18. 硬件探测走注册表，不走 WMI（8.1.2）

旧版启动时无条件查三个 WMI 类，还在每次刷新状态时重查 `Win32_VideoController`。本机实测单个查询约 13 秒，`-Status` 总耗时 15 秒，GUI 点一次模式就冻一次。硬件事实（有没有电池、是不是联想、有没有 Intel 显卡）整场运行不会变，且注册表和本地 API 都能毫秒级拿到同一答案，所以：

- 电池：`GetSystemPowerStatus` 的 `BatteryFlag`（128 = 无电池）。
- 厂商：`HKLM\HARDWARE\DESCRIPTION\System\BIOS` 的 `SystemManufacturer`。
- 显卡名：显示类驱动键（`{4d36e968-...}`）下的 `DriverDesc`。

三个判断各自 memoize、按需探测：只有真要写 OEM 项时才查对应硬件，纯查询路径（`-Status/-ProcList`）一次都不付。布尔缓存的哨兵要用 `-is [bool]` 判断，不能用 `-ne $null`（`$false` 在 PowerShell 里是假值，会被当成"没探到"反复重探）。

顺带一个 PowerShell 5.1 参数绑定坑，写新函数时注意：`[string]` 类型的参数绑整数 `0`，绑进函数里会变成空字符串（不是 `"0"`）；数组里放 `$null`，展开调用原生命令时 `$null` 会被吞掉、少一个参数。给 `powercfg` 这类原生命令拼参数时，数值不要声明 `[string]` 类型，原样接收再在函数内决定写哪一侧。

## 19. 延迟加载 WinForms 程序集：顶层别碰 WinForms 类型（8.1.4）

8.1.2 为提速把 `Add-Type -AssemblyName System.Windows.Forms` 挪进 `Init-GuiAssemblies`，只在 GUI / 守护分支调用。结果是：**模块被 dot-source 的阶段，任何对 `[System.Windows.Forms.*]` 的顶层求值都会失败并静默变成 `$null`**。

`10-Storage.ps1` 顶层的 `$TF_*`（`TextFormatFlags` 组合）正好踩中：CLI 只多刷 5 条 TypeNotFound；GUI 里 `DrawText(..., $null)` 找不到 6 参重载，抛 .NET 未处理异常，窗口根本画不出来。修法是把这些常量移进 `Init-GuiAssemblies`，在 `Add-Type` 之后赋给 `$Global:`——依赖程序集的常量要和程序集同时机求值，不能留在模块顶层。

验证教训：`-Status/-Verify/单测全过` 不等于程序能开。自检要覆盖真实启动路径——从桌面快捷方式（隐藏控制台）拉起 GUI，看窗口是否真的出现、有没有 .NET 异常框。
