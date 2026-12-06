# 在桌面创建《PowerConsole》快捷方式
# 用法：powershell -ExecutionPolicy Bypass -File .\Create-Shortcut.ps1

$ws = New-Object -ComObject WScript.Shell
$desktop = [Environment]::GetFolderPath("Desktop")
$shortcutPath = Join-Path $desktop "PowerConsole.lnk"
$targetScript = Join-Path $PSScriptRoot "PowerConsole.ps1"

if (-not (Test-Path -LiteralPath $targetScript)) {
    Write-Host "找不到主脚本：$targetScript" -ForegroundColor Red
    exit 1
}

# 用绝对路径的 powershell.exe，避免 PATH 被篡改时解析到非预期程序
$psExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
if (-not (Test-Path -LiteralPath $psExe)) { $psExe = "powershell.exe" }

$s = $ws.CreateShortcut($shortcutPath)
$s.TargetPath = $psExe
$s.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$targetScript`""
$s.IconLocation = (Join-Path $PSScriptRoot "assets\PowerConsole.ico") + ",0"
$s.WorkingDirectory = $PSScriptRoot
$s.Description = "一键切换电源方案与显卡策略"
$s.Save()

Write-Host "桌面快捷方式已创建：$shortcutPath" -ForegroundColor Green
