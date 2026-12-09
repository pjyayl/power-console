<#
.SYNOPSIS
    卸载 PowerConsole：删除快捷方式，可选删除安装目录。
.NOTES
    不会删除你已经创建的电源方案（PowerConsole·Game / Work / Saver），
    需要的话用 powercfg /delete <GUID> 自行删除（GUID 用 -Status 查）。
#>
[CmdletBinding()]
param([switch]$KeepFiles, [switch]$Force)

$ErrorActionPreference = "Continue"
$dir = $PSScriptRoot

# 1) 先停守护、删开机启动项。旧版只删桌面/开始菜单的 .lnk：
#    守护进程还在跑并继续切电源方案，开机项还指着马上要被删掉的文件。
$Global:APP_ROOT = $PSScriptRoot
try {
    foreach ($f in @("00-Bootstrap", "20-Power", "56-UiAuto", "80-Auto")) {
        $p = Join-Path $PSScriptRoot ("src\" + $f + ".ps1")
        if (Test-Path -LiteralPath $p) { . $p }
    }
} catch { Write-Host ("加载模块失败：" + $_.Exception.Message) -ForegroundColor DarkYellow }

try {
    if (Get-Command Get-StartupShortcutPath -ErrorAction SilentlyContinue) {
        $lnkStartup = Get-StartupShortcutPath
        if (Test-Path -LiteralPath $lnkStartup) {
            Remove-Item -LiteralPath $lnkStartup -Force -ErrorAction SilentlyContinue
            Write-Host ("已删除开机启动项: " + $lnkStartup) -ForegroundColor Green
        }
    }
} catch { Write-Host ("删除开机启动项失败：" + $_.Exception.Message) -ForegroundColor DarkYellow }

try {
    if ((Get-Command Test-AutoDaemonRunning -ErrorAction SilentlyContinue) -and (Test-AutoDaemonRunning)) {
        if (Stop-AutoDaemon) { Write-Host "已停止后台守护" -ForegroundColor Green }
        else { Write-Host "后台守护未在 6 秒内退出，请稍后重试" -ForegroundColor Yellow }
    }
} catch { Write-Host ("停止后台守护失败：" + $_.Exception.Message) -ForegroundColor DarkYellow }

# 2) 快捷方式
$lnks = @((Join-Path ([Environment]::GetFolderPath("Desktop")) "PowerConsole.lnk"),
          (Join-Path (Join-Path $env:APPDATA "Microsoft\Windows\Start Menu\Programs") "PowerConsole.lnk"))
foreach ($l in $lnks) {
    if (Test-Path -LiteralPath $l) { Remove-Item -LiteralPath $l -Force; Write-Host ("已删除快捷方式: " + $l) -ForegroundColor Green }
}

if ($KeepFiles) { Write-Host "保留安装目录：$dir"; exit 0 }

# 3) 目录（不能删正在被占用的自己 → 交给外部 cmd 延迟删除）
if (-not $Force) {
    $ans = Read-Host "删除安装目录 $dir ？(y/N)"
    if ($ans -ne "y") { Write-Host "已取消，目录保留。"; exit 0 }
}
Write-Host "正在删除 $dir …"
# 先尽力删，删不掉说明脚本文件自身被占用，延后 2 秒用 cmd 收尾
$cmd = "timeout /t 2 >nul & rd /s /q `"$dir`""
Start-Process -FilePath "cmd.exe" -ArgumentList "/c", $cmd -WindowStyle Hidden
