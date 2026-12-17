# ============================================================
#  PowerConsole —— 一键切换 Windows 电源方案与显卡策略
#  PowerConsole.ps1  (entry)
#  License: MIT
# ============================================================
# WinForms/Drawing 只在 GUI 路径与守护托盘需要，纯 CLI 命令（-Status/-Verify 等）不背这个加载成本；
# 需要时调 Init-GuiAssemblies（入口的 GUI 分支与 -AutoDaemon 分支调用）
function Init-GuiAssemblies {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    try { [System.Windows.Forms.Application]::EnableVisualStyles() } catch { }
    # TextFormatFlags 依赖 WinForms 程序集：必须在这里（程序集加载之后）才求值，
    # 放在 10-Storage 顶层会在纯 CLI 加载模块时求值失败变成 $null，GUI 里 DrawText 就找不到重载。
    $Global:TF_CENTER  = [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
    $Global:TF_LEFT    = [System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::Top
    $Global:TF_ELLIP   = $Global:TF_LEFT -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
    $Global:TF_VCENTER = $Global:TF_LEFT -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
    $Global:TF_RIGHT   = [System.Windows.Forms.TextFormatFlags]::Right -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
}

# 幂等：同一 PowerShell 会话里重复加载本脚本时，NativeApi 已存在会抛错并中断后续全部函数定义
if (-not ("NativeApi" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class NativeApi {
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] public static extern IntPtr GetDC(IntPtr hWnd);
    [DllImport("user32.dll")] public static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
    [DllImport("gdi32.dll")] public static extern int GetDeviceCaps(IntPtr hdc, int nIndex);
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);
    [DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr hwnd, int attr, out int val, int size);
    [DllImport("kernel32.dll")] public static extern bool GetSystemPowerStatus(out SPS s);
    [StructLayout(LayoutKind.Sequential)] public struct SPS {
        public byte ACLineStatus; public byte BatteryFlag; public byte BatteryLifePercent;
        public byte Reserved1; public int BatteryLifeTime; public int BatteryFullLifeTime;
    }
}
"@
}
[void][NativeApi]::SetProcessDPIAware()
# DPI 缩放只在 GUI 路径用（所有几何经 P() 换算）；纯 CLI 不探 DC，省一次 GDI 调用
$Global:S = 1.0
function Init-DpiScale {
    if ($Global:DpiInited) { return }
    $Global:DpiInited = $true
    $hdc0 = [NativeApi]::GetDC([IntPtr]::Zero)
    $dpi0 = [NativeApi]::GetDeviceCaps($hdc0, 88)
    [void][NativeApi]::ReleaseDC([IntPtr]::Zero, $hdc0)
    if ($dpi0 -le 0) { $dpi0 = 96 }
    $Global:S = $dpi0 / 96.0
}

$ErrorActionPreference = "Continue"

# 应用根目录：入口脚本所在目录（被 dot-source 时 $PSScriptRoot 是 src\，所以优先用入口设置的 $Global:APP_ROOT）
$SCRIPT_DIR = if ($Global:APP_ROOT) { $Global:APP_ROOT } else { $PSScriptRoot }
if (-not $SCRIPT_DIR) { $SCRIPT_DIR = Split-Path -Parent $MyInvocation.MyCommand.Path }

$CONFIG_DIR      = Join-Path $SCRIPT_DIR "config"
$LOG_DIR         = Join-Path $SCRIPT_DIR "logs"
foreach ($d in @($CONFIG_DIR, $LOG_DIR)) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d -Force | Out-Null }
}
$LOG_PATH        = Join-Path $LOG_DIR "console.log"
$CFG_PATH        = Join-Path $CONFIG_DIR "settings.json"
$MODES_PATH      = Join-Path $CONFIG_DIR "modes.json"
$GPU_BACKUP_PATH = Join-Path $CONFIG_DIR "gpu-backup.json"

$script:FailCount = 0

# ---------- 尺寸换算：设计稿按 96dpi 写，乘以屏幕缩放 ----------
function P { param([double]$v) return [int][Math]::Round($v * $Global:S) }

# ---------- 颜色工具 ----------
function RGB { param([int]$r, [int]$g, [int]$b) return [System.Drawing.Color]::FromArgb(255, $r, $g, $b) }
function WithAlpha { param($c, [int]$a) return [System.Drawing.Color]::FromArgb($a, $c.R, $c.G, $c.B) }
function MixColor {
    param($a, $b, [double]$t)
    $r = [int]($a.R + (($b.R - $a.R) * $t))
    $g = [int]($a.G + (($b.G - $a.G) * $t))
    $bb = [int]($a.B + (($b.B - $a.B) * $t))
    return [System.Drawing.Color]::FromArgb(255, $r, $g, $bb)
}

# ============================================================
#  主题
# ============================================================
# 主题表改为函数构造：旧版在 dot-source 时就执行约 40 次 RGB()/FromArgb，
# 纯 CLI 路径根本不用画控件，白付这笔开销
function New-ThemeTable {
  return @{
    light = @{
        Bg        = (RGB 245 246 249)
        Header    = (RGB 255 255 255)
        Card      = (RGB 255 255 255)
        Border    = (RGB 221 225 233)
        Divider   = (RGB 232 235 242)
        Text      = (RGB 32 33 36)
        Sub       = (RGB 96 101 112)
        Faint     = (RGB 136 141 152)
        Shadow    = (RGB 148 158 178)
        Neutral   = (RGB 92 102 122)
        Ghost     = (RGB 249 250 252)
        GhostH    = (RGB 240 242 247)
        Game      = (RGB 255 74 104)
        AI        = (RGB 10 132 255)
        Saver     = (RGB 40 190 96)
        Gold      = (RGB 240 150 20)
        Teal      = (RGB 0 168 200)
        Purple    = (RGB 168 84 220)
        Warn      = (RGB 232 120 20)
        # accent 块上的前景色：亮色块（金/绿/青）白字对比只有 2:1 左右，改深色字
        OnGame    = (RGB 255 255 255)
        OnAI      = (RGB 255 255 255)
        OnSaver   = (RGB 255 255 255)
        OnGold    = (RGB 92 52 0)
        OnTeal    = (RGB 255 255 255)
        OnPurple  = (RGB 255 255 255)
        # 状态语义色（toast 圆点等不再借用业务 accent）
        Ok        = (RGB 40 190 96)
        WarnC     = (RGB 232 120 20)
        Info      = (RGB 120 130 150)
        # 交互状态混色比例与阴影透明度（原来散落在各 Paint 里的魔术数字，统一从这里取）
        HoverMix   = 0.06
        PressMix   = 0.11
        GhostPress = 0.07
        ShadowHi   = 26
        ShadowLo   = 16
        DarkTitle = 0
    }
    dark = @{
        Bg        = (RGB 22 25 33)
        Header    = (RGB 28 32 42)
        Card      = (RGB 40 45 60)
        Border    = (RGB 64 71 92)
        Divider   = (RGB 52 58 76)
        Text      = (RGB 236 239 246)
        Sub       = (RGB 168 175 196)
        Faint     = (RGB 128 136 158)
        Shadow    = (RGB 0 0 0)
        Neutral   = (RGB 132 142 168)
        Ghost     = (RGB 33 37 48)
        GhostH    = (RGB 43 48 62)
        Game      = (RGB 255 58 116)
        AI        = (RGB 20 150 255)
        Saver     = (RGB 36 214 138)
        Gold      = (RGB 255 172 32)
        Teal      = (RGB 0 200 214)
        Purple    = (RGB 176 92 255)
        Warn      = (RGB 255 160 60)
        # accent 块上的前景色：亮色块（金/绿/青）白字对比只有 2:1 左右，改深色字
        OnGame    = (RGB 255 255 255)
        OnAI      = (RGB 255 255 255)
        OnSaver   = (RGB 20 60 38)
        OnGold    = (RGB 92 52 0)
        OnTeal    = (RGB 16 48 54)
        OnPurple  = (RGB 255 255 255)
        # 状态语义色（toast 圆点等不再借用业务 accent）
        Ok        = (RGB 36 214 138)
        WarnC     = (RGB 255 160 60)
        Info      = (RGB 132 142 168)
        # 交互状态混色比例与阴影透明度（原来散落在各 Paint 里的魔术数字，统一从这里取）
        HoverMix   = 0.06
        PressMix   = 0.11
        GhostPress = 0.07
        ShadowHi   = 34
        ShadowLo   = 22
        DarkTitle = 1
    }
  }
}

# 主题表懒构造：第一次需要（GUI/守护）时才建，之后复用
function Get-ThemeTable {
    if (-not $Global:THEMES) { $Global:THEMES = New-ThemeTable }
    return $Global:THEMES
}

# ============================================================
#  文件读写（目录可能被同步客户端短暂占用 → 重试 + 共享打开）
# ============================================================