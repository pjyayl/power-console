# 静默启动器：双击本文件即可，不弹控制台窗口
# （本文件必须保存为 UTF-8 with BOM，否则 Windows PowerShell 5.1 会按 ANSI 解码导致中文乱码）

$entry = Join-Path $PSScriptRoot "PowerConsole.ps1"
if (-not (Test-Path -LiteralPath $entry)) {
    Add-Type -AssemblyName System.Windows.Forms
    [void][System.Windows.Forms.MessageBox]::Show("找不到主程序：$entry", "启动失败")
    exit 1
}

$psExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
if (-not (Test-Path -LiteralPath $psExe)) { $psExe = "powershell.exe" }

Start-Process -FilePath $psExe -ArgumentList @(
    "-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden",
    "-File", "`"$entry`""
) -WorkingDirectory $PSScriptRoot
