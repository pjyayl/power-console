<#
.SYNOPSIS
    把 PowerConsole 安装到本机用户目录，并创建桌面 / 开始菜单快捷方式。
.DESCRIPTION
    默认安装到 %LOCALAPPDATA%\PowerConsole（不需要管理员权限）。
    绿色使用也完全可以：解压后直接双击 Start-PowerConsole.ps1。
.EXAMPLE
    powershell -ExecutionPolicy Bypass -File .\Install.ps1
    powershell -ExecutionPolicy Bypass -File .\Install.ps1 -InstallDir "D:\Tools\PowerConsole" -StartMenu
#>
[CmdletBinding()]
param(
    [string]$InstallDir = (Join-Path $env:LOCALAPPDATA "PowerConsole"),
    [switch]$StartMenu,
    [switch]$NoShortcut
)

$ErrorActionPreference = "Stop"
$src = $PSScriptRoot
Write-Host "源目录 : $src"
Write-Host "目标目录: $InstallDir"

# --- 复制文件 ---
New-Item -ItemType Directory -Path $InstallDir -Force | Out-Null
$items = @("PowerConsole.ps1", "Start-PowerConsole.ps1", "Create-Shortcut.ps1", "Uninstall.ps1",
           "README.md", "LICENSE", "src", "config", "assets")
foreach ($it in $items) {
    $p = Join-Path $src $it
    if (-not (Test-Path -LiteralPath $p)) { Write-Host ("  跳过（不存在）: " + $it) -ForegroundColor DarkYellow; continue }
    if ($it -eq "config") {
        # 配置文件只在目标不存在时复制：-Recurse -Force 覆盖会冲掉用户手改过的
        # modes.json（三档参数）与 settings.json（已创建的方案 GUID）。
        $dstCfg = Join-Path $InstallDir "config"
        New-Item -ItemType Directory -Path $dstCfg -Force | Out-Null
        foreach ($cf in @(Get-ChildItem -LiteralPath $p -File)) {
            $dst = Join-Path $dstCfg $cf.Name
            if (Test-Path -LiteralPath $dst) {
                Write-Host ("  保留已有配置: config\" + $cf.Name) -ForegroundColor DarkYellow
            } else {
                Copy-Item -LiteralPath $cf.FullName -Destination $dst -Force
            }
        }
    } elseif ($it -eq "src" -or $it -eq "assets") {
        Copy-Item -LiteralPath $p -Destination $InstallDir -Recurse -Force
    } else {
        Copy-Item -LiteralPath $p -Destination $InstallDir -Force
    }
}
# 安装后只清日志；配置必须留着（settings.json 记着已创建的电源方案 GUID，删了就得重建）
$oldLog = Join-Path $InstallDir "logs\console.log"
if (Test-Path -LiteralPath $oldLog) { Remove-Item -LiteralPath $oldLog -Force -ErrorAction SilentlyContinue }
Write-Host "  文件已复制" -ForegroundColor Green

# --- 快捷方式 ---
if (-not $NoShortcut) {
    $ws = New-Object -ComObject WScript.Shell
    $psExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path -LiteralPath $psExe)) { $psExe = "powershell.exe" }
    $target = Join-Path $InstallDir "PowerConsole.ps1"
    $icon = Join-Path $InstallDir "assets\PowerConsole.ico"

    $targets = @((Join-Path ([Environment]::GetFolderPath("Desktop")) "PowerConsole.lnk"))
    if ($StartMenu) {
        $sm = Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs"
        $targets += (Join-Path $sm "PowerConsole.lnk")
    }
    foreach ($lnk in $targets) {
        $s = $ws.CreateShortcut($lnk)
        $s.TargetPath = $psExe
        $s.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$target`""
        $s.IconLocation = "$icon,0"
        $s.WorkingDirectory = $InstallDir
        $s.Description = "PowerConsole —— 一键切换电源方案与显卡策略"
        $s.Save()
        Write-Host ("  快捷方式: " + $lnk) -ForegroundColor Green
    }
}

Write-Host ""
Write-Host "安装完成。双击桌面图标即可启动，或命令行：" -ForegroundColor Cyan
Write-Host ("  powershell -ExecutionPolicy Bypass -File `"" + (Join-Path $InstallDir "PowerConsole.ps1") + "`" -Status")
Write-Host ("卸载：powershell -ExecutionPolicy Bypass -File `"" + (Join-Path $InstallDir "Uninstall.ps1") + "`"")
