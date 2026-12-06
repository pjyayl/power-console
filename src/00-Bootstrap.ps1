# ============================================================
#  PowerConsole —— 一键切换 Windows 电源方案与显卡策略
#  PowerConsole.ps1  (entry)
#  License: MIT
# ============================================================
Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()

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
}
"@
}
[void][NativeApi]::SetProcessDPIAware()
$hdc0 = [NativeApi]::GetDC([IntPtr]::Zero)
$dpi0 = [NativeApi]::GetDeviceCaps($hdc0, 88)
[void][NativeApi]::ReleaseDC([IntPtr]::Zero, $hdc0)
if ($dpi0 -le 0) { $dpi0 = 96 }
$Global:S = $dpi0 / 96.0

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
$THEMES = @{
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
        DarkTitle = 1
    }
}

# ============================================================
#  文件读写（任务看板目录有同步客户端，文件会被短暂占用 → 重试 + 共享打开）
# ============================================================