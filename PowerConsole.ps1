<#
.SYNOPSIS
    PowerConsole —— 一键切换 Windows 电源方案与显卡策略。

.DESCRIPTION
    三档预设（切换时按 config\modes.json 逐项写入，可自行改数值）：
      game  游戏：CPU 不降频、屏幕常亮、PCIe/无线不休眠、能效偏好拉到性能
      ai    办公：CPU 上限 100% 但走平衡能效偏好，够快又不起风扇
      saver 省电：限制 CPU 上限、缩短关屏与睡眠、电池下转休眠

.EXAMPLE
    .\PowerConsole.ps1                 # 打开图形界面
    .\PowerConsole.ps1 -Mode game      # 直接切游戏模式（不弹窗，可做快捷键）
    .\PowerConsole.ps1 -Mode balanced  # 回系统平衡
    .\PowerConsole.ps1 -Status         # 看当前用的是哪个方案
    .\PowerConsole.ps1 -Verify         # 按 modes.json 自检三档参数是否真的写进去了
    .\PowerConsole.ps1 -ProcList       # 列出已保存的进程优先级/核心规则及当前状态
    .\PowerConsole.ps1 -ProcApply      # 把已保存的进程规则应用一遍（可放开机任务）
    .\PowerConsole.ps1 -AutoStatus     # 看自动切换规则与后台守护状态
    .\PowerConsole.ps1 -AutoDaemon     # 前台启动自动切换守护（一般由界面/开机项拉起）
#>
[CmdletBinding()]
param(
    [ValidateSet("game", "ai", "saver", "balanced")]
    [string]$Mode,
    [switch]$Status,
    [switch]$Verify,
    [switch]$Quiet,
    [switch]$NoGui,
    [switch]$ProcList,
    [switch]$ProcApply,
    [switch]$AutoDaemon,
    [switch]$AutoStatus
)

$ErrorActionPreference = "Continue"

# 入口目录（被 dot-source 时 $PSScriptRoot 会变成 src\，所以先固定下来）
$Global:APP_ROOT = $PSScriptRoot
if (-not $Global:APP_ROOT) { $Global:APP_ROOT = Split-Path -Parent $MyInvocation.MyCommand.Path }

$Global:APP_VERSION = "8.1.2"

# 按运行方式决定加载集：无界面命令不加载 WinForms 界面模块（50/55/56/60），
# 纯查询（-Status/-AutoStatus）也不必编译进程/自动切换的原生代码（45/80）。GUI 与守护按需加载。
$isGuiRun = -not ($Status -or $Verify -or $Mode -or $NoGui -or $ProcList -or $ProcApply -or $AutoStatus -or $AutoDaemon)
$load = [System.Collections.Generic.List[string]]@("00-Bootstrap", "10-Storage", "20-Power", "30-Modes", "70-Cli")
if ($ProcList -or $ProcApply -or $isGuiRun) { $load.Add("45-Process") }
if ($AutoDaemon -or $AutoStatus -or $isGuiRun) { $load.Add("80-Auto") }
if ($isGuiRun) {
    $load.Add("40-Gpu"); $load.Add("50-Ui"); $load.Add("55-UiProcess"); $load.Add("56-UiAuto"); $load.Add("60-Main")
}
foreach ($f in $load) {
    $p = Join-Path $Global:APP_ROOT ("src\" + $f + ".ps1")
    if (-not (Test-Path -LiteralPath $p)) {
        Write-Host ("缺少模块: " + $p) -ForegroundColor Red
        exit 2
    }
    . $p
}

# 硬件探测全部懒加载+缓存（见 20-Power 的 Test-HwLenovo/Test-HwIntelGpu/Test-HasBattery）：
# 入口不再无条件探测，-Status 这类纯查询能省掉数秒的 WMI/注册表枚举开销；HasBattery 只在真用到时经 Test-HasBattery 取
$Global:IsAdmin = Test-IsAdmin
$Global:ModeCfg = Load-ModeConfig

if (-not (Test-Path -LiteralPath $CFG_PATH)) { Save-Config $Global:Config }

# ---------- 自动切换守护（无界面常驻，带托盘图标） ----------
if ($AutoDaemon) {
    Init-GuiAssemblies
    Init-DpiScale
    Init-GuiTheme
    Invoke-AutoDaemon
    return
}

# ---------- 无界面分支 ----------
if ($Status -or $Verify -or $Mode -or $NoGui -or $ProcList -or $ProcApply -or $AutoStatus) {
    Invoke-Cli -Mode $Mode -Status:$Status -Verify:$Verify -Quiet:$Quiet -ProcList:$ProcList -ProcApply:$ProcApply -AutoStatus:$AutoStatus
    return
}

# ---------- 图形界面 ----------
try {
    Init-GuiAssemblies
    Init-DpiScale
    Init-GuiTheme
    Init-Fonts
    $Global:ThemeName = $Global:Config.Theme
    $themes = Get-ThemeTable
    if (-not $themes.ContainsKey($Global:ThemeName)) { $Global:ThemeName = "light" }
    $Global:T = $themes[$Global:ThemeName]
    Show-Main
} catch {
    Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
    [void][System.Windows.Forms.MessageBox]::Show("程序启动时发生错误：`r`n" + $_.Exception.Message + "`r`n`r`n" + $_.ScriptStackTrace, "启动失败")
}
