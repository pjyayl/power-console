# ============================================================
#  80-Auto —— 自动切换（插电 / 电池 / 指定程序 / 空闲）
#
#  两种运行方式：
#    1) 控制台开着时，主窗口的定时器也会按同一套规则评估（可选，默认关）
#    2) 守护进程：后台常驻 + 托盘图标，关掉控制台也继续工作
#       启动：PowerConsole.ps1 -AutoDaemon（由 Start-AutoDaemon 拉起，隐藏窗口）
#
#  规则文件 config\auto-rules.json：
#    enabled        总开关
#    powerLine.ac   插电时切到哪个模式（game/ai/saver/balanced）
#    powerLine.dc   电池时
#    processes[]    前台程序命中即切：{ exe, mode }
#    idle.minutes   空闲多少分钟后切（0 = 不做）
#    idle.mode      空闲时切到哪个模式
#
#  只有「触发原因」变化时才切，避免每 3 秒重复写注册表；
#  手动切换后若触发原因没变，不会被立刻改回去。
# ============================================================

$AUTO_RULES_PATH = Join-Path $CONFIG_DIR "auto-rules.json"
$AUTO_STATE_PATH = Join-Path $CONFIG_DIR "auto-state.json"
$AUTO_STOP_FLAG  = Join-Path $CONFIG_DIR "auto-stop.flag"
$AUTO_MUTEX_NAME = "Local\PowerConsoleAutoDaemon"

if (-not ("AutoNative" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
public static class AutoNative {
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] public static extern bool GetLastInputInfo(ref LASTINPUTINFO i);
    [StructLayout(LayoutKind.Sequential)] public struct LASTINPUTINFO { public uint cbSize; public uint dwTime; }
    [DllImport("kernel32.dll")] public static extern bool GetSystemPowerStatus(out SPS s);
    [StructLayout(LayoutKind.Sequential)] public struct SPS {
        public byte ACLineStatus; public byte BatteryFlag; public byte BatteryLifePercent;
        public byte Reserved1; public int BatteryLifeTime; public int BatteryFullLifeTime;
    }
}
"@ -ErrorAction SilentlyContinue
}

function New-DefaultAutoRules {
    return [PSCustomObject]@{
        version      = 1
        enabled      = $false
        powerLine    = [PSCustomObject]@{ ac = "game"; dc = "saver" }
        processes    = @()
        idle         = [PSCustomObject]@{ minutes = 0; mode = "saver" }
    }
}

function Load-AutoRules {
    if (-not (Test-Path -LiteralPath $AUTO_RULES_PATH)) { return (New-DefaultAutoRules) }
    # 守护进程每 3 秒评估一次：文件没变就复用上次的解析结果，不重复读盘+反序列化
    try {
        $mt = (Get-Item -LiteralPath $AUTO_RULES_PATH -ErrorAction Stop).LastWriteTimeUtc.Ticks
        if ($Global:AutoRulesCache -and $Global:AutoRulesCacheTicks -eq $mt) { return $Global:AutoRulesCache }
    } catch { $mt = 0 }
    try {
        $txt = Read-TextFileSafe -Path $AUTO_RULES_PATH
        if (-not $txt) { return (New-DefaultAutoRules) }
        $o = $txt | ConvertFrom-Json
        $d = New-DefaultAutoRules
        foreach ($p in @("enabled", "powerLine", "processes", "idle", "version")) {
            if (-not $o.PSObject.Properties[$p]) { $o | Add-Member -NotePropertyName $p -NotePropertyValue $d.$p }
        }
        if (-not $o.powerLine) { $o.powerLine = $d.powerLine }
        if (-not $o.idle) { $o.idle = $d.idle }
        if (-not $o.processes) { $o.processes = @() }
        $Global:AutoRulesCache = $o
        $Global:AutoRulesCacheTicks = $mt
        return $o
    } catch {
        Write-Log ("读取自动规则失败: " + $_.Exception.Message)
        return (New-DefaultAutoRules)
    }
}

function Save-AutoRules {
    param($Rules)
    try {
        Write-TextFileSafe -Path $AUTO_RULES_PATH -Text (($Rules | ConvertTo-Json -Depth 6) + "`r`n") | Out-Null
        $Global:AutoRulesCache = $null
        $Global:AutoRulesCacheTicks = 0
        return $true
    } catch {
        Write-Log ("保存自动规则失败: " + $_.Exception.Message)
        return $false
    }
}

function Get-AutoState {
    if (-not (Test-Path -LiteralPath $AUTO_STATE_PATH)) { return $null }
    # 与 Load-AutoRules 同理：守护每 3 秒读一次状态比对触发键，文件没变直接复用
    try {
        $mt = (Get-Item -LiteralPath $AUTO_STATE_PATH -ErrorAction Stop).LastWriteTimeUtc.Ticks
        if ($null -ne $Global:AutoStateCache -and $Global:AutoStateCacheTicks -eq $mt) { return $Global:AutoStateCache }
    } catch { $mt = 0 }
    try {
        $st = ((Read-TextFileSafe -Path $AUTO_STATE_PATH) | ConvertFrom-Json)
        $Global:AutoStateCache = $st
        $Global:AutoStateCacheTicks = $mt
        return $st
    } catch { return $null }
}

function Save-AutoState {
    param($Obj)
    try {
        Write-TextFileSafe -Path $AUTO_STATE_PATH -Text (($Obj | ConvertTo-Json -Depth 4) + "`r`n") | Out-Null
        $Global:AutoStateCache = $Obj
        try { $Global:AutoStateCacheTicks = (Get-Item -LiteralPath $AUTO_STATE_PATH -ErrorAction Stop).LastWriteTimeUtc.Ticks } catch { $Global:AutoStateCacheTicks = 0 }
    } catch { }
}

function Test-OnAcPower {
    try {
        $s = New-Object AutoNative+SPS
        if ([AutoNative]::GetSystemPowerStatus([ref]$s)) {
            if ($s.BatteryFlag -eq 128) { return $true }   # 无电池 = 台式机
            return ($s.ACLineStatus -eq 1)
        }
    } catch { }
    return $true
}

function Get-IdleSeconds {
    try {
        $li = New-Object AutoNative+LASTINPUTINFO
        $li.cbSize = [uint32][System.Runtime.InteropServices.Marshal]::SizeOf($li)
        if ([AutoNative]::GetLastInputInfo([ref]$li)) {
            $ticks = [Environment]::TickCount - $li.dwTime
            if ($ticks -lt 0) { $ticks = 0 }
            return [int]($ticks / 1000)
        }
    } catch { }
    return 0
}

function Get-ForegroundProcessName {
    try {
        $h = [AutoNative]::GetForegroundWindow()
        if ($h -eq [IntPtr]::Zero) { return "" }
        $pid2 = [uint32]0
        [void][AutoNative]::GetWindowThreadProcessId($h, [ref]$pid2)
        if ($pid2 -eq 0) { return "" }
        $p = Get-Process -Id $pid2 -ErrorAction SilentlyContinue
        if ($p) { return ($p.ProcessName + ".exe") }
    } catch { }
    return ""
}

function Test-AutoDaemonRunning {
    try {
        $m = [System.Threading.Mutex]::OpenExisting($AUTO_MUTEX_NAME)
        $m.Dispose()
        return $true
    } catch { return $false }
}

function Start-AutoDaemon {
    if (Test-AutoDaemonRunning) { return $true }
    Remove-Item -LiteralPath $AUTO_STOP_FLAG -Force -ErrorAction SilentlyContinue
    $entry = Join-Path $Global:APP_ROOT "PowerConsole.ps1"
    try {
        Start-Process -FilePath "powershell.exe" -WindowStyle Hidden -ArgumentList @(
            "-NoProfile", "-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden",
            "-File", ('"' + $entry + '"'), "-AutoDaemon"
        ) | Out-Null
    } catch {
        Write-Log ("启动自动切换守护失败: " + $_.Exception.Message)
        return $false
    }
    # 冷启动要拉起一个完整的 PowerShell 会话并 dot-source 12 个模块，5 秒不够：
    # 旧版 20×250ms 就宣判"启动失败"，实际守护再过几秒才就绪。给到 20 秒。
    $waited = 0
    for ($i = 0; $i -lt 80; $i++) {
        Start-Sleep -Milliseconds 250
        $waited += 250
        if (Test-AutoDaemonRunning) { return $true }
    }
    Write-Log ("启动自动切换守护超时（已等待 " + [int]($waited / 1000) + " 秒）")
    return $false
}

# 用停止标志文件优雅退出（不杀进程，避免误伤）
function Stop-AutoDaemon {
    if (-not (Test-AutoDaemonRunning)) { return $true }
    try { Set-Content -LiteralPath $AUTO_STOP_FLAG -Value "stop" -Encoding ASCII } catch { }
    for ($i = 0; $i -lt 24; $i++) {
        Start-Sleep -Milliseconds 250
        if (-not (Test-AutoDaemonRunning)) {
            Remove-Item -LiteralPath $AUTO_STOP_FLAG -Force -ErrorAction SilentlyContinue
            return $true
        }
    }
    return $false
}

# ============================================================
#  单次评估（守护与主界面共用）
#  返回 @{ Mode; Reason; Changed }
# ============================================================
function Invoke-AutoEvaluate {
    param([switch]$Force)
    $rules = Load-AutoRules
    if (-not $rules.enabled) { return @{ Mode = ""; Reason = "未启用"; Changed = $false } }

    $target = ""
    $reason = ""

    $fg = Get-ForegroundProcessName
    if ($fg) {
        foreach ($p in @($rules.processes)) {
            if ($p -and $p.exe -and ($fg -ieq $p.exe)) {
                $target = [string]$p.mode
                $reason = "前台 " + $fg
                break
            }
        }
    }

    if (-not $target -and $rules.idle -and [int]$rules.idle.minutes -gt 0) {
        $idle = Get-IdleSeconds
        if ($idle -ge ([int]$rules.idle.minutes * 60)) {
            $target = [string]$rules.idle.mode
            $reason = "空闲 " + $rules.idle.minutes + " 分钟"
        }
    }

    if (-not $target) {
        $onAc = Test-OnAcPower
        $target = if ($onAc) { [string]$rules.powerLine.ac } else { [string]$rules.powerLine.dc }
        $reason = if ($onAc) { "插电" } else { "电池" }
    }

    if (-not $target) { return @{ Mode = ""; Reason = "无目标"; Changed = $false } }

    $key = $reason + "|" + $target
    $st = Get-AutoState
    $lastKey = if ($st) { [string]$st.lastTrigger } else { "" }
    if (-not $Force -and $key -eq $lastKey) {
        return @{ Mode = $target; Reason = $reason; Changed = $false }
    }

    $cur = "other"
    try { $cur = Get-ModeFromGuid (Get-ActiveSchemeGuid) } catch { }
    $changed = $false
    if ($cur -ne $target) {
        try {
            [void](Apply-Mode $target)
            $changed = $true
            Write-Log ("自动切换: " + $reason + " → " + (Get-ModeLabel $target))
        } catch {
            Write-Log ("自动切换失败: " + $_.Exception.Message)
        }
    }

    Save-AutoState ([PSCustomObject]@{
        lastTrigger = $key
        lastMode    = $target
        lastReason  = $reason
        at          = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        changed     = $changed
    })
    return @{ Mode = $target; Reason = $reason; Changed = $changed }
}

# ============================================================
#  守护进程（被 -AutoDaemon 调用）
# ============================================================
function Invoke-AutoDaemon {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing

    $mutex = New-Object System.Threading.Mutex($false, $AUTO_MUTEX_NAME)
    $got = $false
    try { $got = $mutex.WaitOne(0) }
    catch [System.Threading.AbandonedMutexException] {
        # 上次守护是被强杀/断电结束的：互斥体已被我们接管，应当继续启动而不是判失败
        $got = $true
    } catch { $got = $false }
    if (-not $got) {
        Write-Host "自动切换守护已在运行。"
        return
    }

    # 上一次 Stop-AutoDaemon 超时留下的停止标志会让本次启动几秒后就自己退出（PC-10）。
    # 拿到互斥体说明当前没有别的守护在跑，此时清掉是安全的。
    Remove-Item -LiteralPath $AUTO_STOP_FLAG -Force -ErrorAction SilentlyContinue

    $script:AutoPaused = $false
    $script:AutoLastText = "启动中"

    $icon = $null
    try {
        $icoPath = Join-Path $Global:APP_ROOT "assets\PowerConsole.ico"
        if (Test-Path -LiteralPath $icoPath) { $icon = New-Object System.Drawing.Icon($icoPath) }
    } catch { }
    if (-not $icon) { $icon = [System.Drawing.SystemIcons]::Application }

    $tray = New-Object System.Windows.Forms.NotifyIcon
    $tray.Icon = $icon
    $tray.Text = "PowerConsole 自动切换"
    $tray.Visible = $true

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $miState = New-Object System.Windows.Forms.ToolStripMenuItem
    $miState.Text = "当前：—"
    $miState.Enabled = $false
    [void]$menu.Items.Add($miState)

    $miPause = New-Object System.Windows.Forms.ToolStripMenuItem
    $miPause.Text = "暂停自动切换"
    $miPause.Add_Click({
        $script:AutoPaused = -not $script:AutoPaused
        $miPause.Text = if ($script:AutoPaused) { "恢复自动切换" } else { "暂停自动切换" }
        $tray.Text = if ($script:AutoPaused) { "PowerConsole（已暂停）" } else { "PowerConsole 自动切换" }
    })
    [void]$menu.Items.Add($miPause)

    $miOpen = New-Object System.Windows.Forms.ToolStripMenuItem
    $miOpen.Text = "打开控制台"
    $miOpen.Add_Click({
        try {
            Start-Process -FilePath "powershell.exe" -ArgumentList @(
                "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
                ('"' + (Join-Path $Global:APP_ROOT "PowerConsole.ps1") + '"')) | Out-Null
        } catch { }
    })
    [void]$menu.Items.Add($miOpen)

    [void]$menu.Items.Add((New-Object System.Windows.Forms.ToolStripSeparator))

    $miExit = New-Object System.Windows.Forms.ToolStripMenuItem
    $miExit.Text = "退出"
    $miExit.Add_Click({
        try {
            $script:AutoStopping = $true
            $tray.Visible = $false
            $timer.Stop()
            [System.Windows.Forms.Application]::ExitThread()
        } catch { }
    })
    [void]$menu.Items.Add($miExit)

    $tray.ContextMenuStrip = $menu

    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 3000
    $timer.Add_Tick({
        try {
            if (Test-Path -LiteralPath $AUTO_STOP_FLAG) {
                $timer.Stop(); $tray.Visible = $false
                [System.Windows.Forms.Application]::ExitThread()
                return
            }
            if ($script:AutoPaused) { return }
            $r = Invoke-AutoEvaluate
            if ($r.Mode) {
                $label = Get-ModeLabel $r.Mode
                $txt = "当前：" + $label + "（" + $r.Reason + "）"
                if ($miState.Text -ne $txt) { $miState.Text = $txt; $tray.Text = "PowerConsole · " + $label }
            } else {
                if ($miState.Text -ne "当前：未启用") { $miState.Text = "当前：未启用" }
            }
        } catch {
            Write-Log ("自动切换循环异常: " + $_.Exception.Message)
        }
    })
    $timer.Start()

    # 第一次立即评估
    try { $r0 = Invoke-AutoEvaluate; if ($r0.Mode) { $miState.Text = "当前：" + (Get-ModeLabel $r0.Mode) + "（" + $r0.Reason + "）" } } catch { }

    Write-Log "自动切换守护已启动"
    # 保留上次触发键：否则守护一启动就会把当前条件当成新事件再切一次
    $prev = Get-AutoState
    Save-AutoState ([PSCustomObject]@{
        lastTrigger = $(if ($prev) { [string]$prev.lastTrigger } else { "" })
        lastMode    = $(if ($prev) { [string]$prev.lastMode } else { "" })
        lastReason  = "守护启动"
        at          = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        changed     = $false
        pid         = $PID
    })

    try {
        [System.Windows.Forms.Application]::Run()
    } finally {
        try { $timer.Stop() } catch { }
        try { $tray.Visible = $false; $tray.Dispose() } catch { }
        try { $menu.Dispose() } catch { }
        Write-Log "自动切换守护已退出"
        try { $mutex.ReleaseMutex() } catch { }
        $mutex.Dispose()
    }
}
