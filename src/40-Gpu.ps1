# 显卡偏好注册表位置：HKCU 下没有 "Windows" 这一层（见 docs/DESIGN.md），
# 写成 HKCU:\Software\Microsoft\Windows\...\UserGpuPreferences 会永远读不到也写不进。
$GPU_PREF_REG     = "HKCU:\Software\Microsoft\DirectX\UserGpuPreferences"
# 系统目录里的程序不给设偏好：改了也只会拖慢系统组件，还会污染偏好表
$EXCLUDE_PATTERNS = @("\Windows\System32\", "\Windows\SysWOW64\")

function Ensure-GpuRegKey {
    if (-not (Test-Path $GPU_PREF_REG)) { New-Item -Path $GPU_PREF_REG -Force | Out-Null }
}

# 整键缓存：一次 Get-ItemProperty 拿全部程序偏好，避免 N 个进程 × N 次注册表读取
# （显卡管理窗口与备份都会遍历上百个进程，逐个读会让窗口明显卡顿）
function Get-GpuPreferenceMap {
    param([switch]$Force)
    if ($Global:GpuPrefCache -and (-not $Force)) { return $Global:GpuPrefCache }
    $map = @{}
    try {
        if (Test-Path $GPU_PREF_REG) {
            $props = Get-ItemProperty -Path $GPU_PREF_REG -ErrorAction SilentlyContinue
            if ($props) {
                foreach ($name in @($props.PSObject.Properties | Where-Object {
                            $_.Name -notmatch '^(PSPath|PSParentPath|PSChildName|PSProvider|PSDrive)$' })) {
                    $map[$name.Name] = [string]$name.Value
                }
            }
        }
    } catch { }
    $Global:GpuPrefCache = $map
    return $map
}

function Get-GpuPreference {
    param([string]$ExePath)
    $map = Get-GpuPreferenceMap
    if ($map.ContainsKey($ExePath)) { return $map[$ExePath] }
    return $null
}

function Get-GpuPreferenceLabel {
    param([string]$ExePath)
    $val = Get-GpuPreference -ExePath $ExePath
    if ($val -match "GpuPreference=(\d)") {
        switch ($matches[1]) {
            "0" { return "系统默认" }
            "1" { return "集显(省电)" }
            "2" { return "独显(高性能)" }
            default { return "系统默认" }
        }
    }
    return "系统默认"
}

function Set-GpuPreference {
    param([string]$ExePath, [int]$Preference)
    try {
        Ensure-GpuRegKey
        # 不整值覆盖：Windows 会在同一字符串里写 AppStatus=0 之类的旁路字段，
        # 直接拼接 "GpuPreference=N;" 会把它们抹掉。保留原有其它字段，只替换/追加本项。
        # 当前值优先读整键缓存（Get-GpuPreferenceMap），省得成百个程序逐个打注册表
        $cur = ""
        try {
            $cached = Get-GpuPreferenceMap
            if ($cached.ContainsKey($ExePath)) { $cur = [string]$cached[$ExePath] }
            else { $cur = [string](Get-ItemProperty -Path $GPU_PREF_REG -Name $ExePath -ErrorAction SilentlyContinue).$ExePath }
        } catch { }
        $parts = @()
        if ($cur) {
            foreach ($seg in ($cur -split ";")) {
                $t = $seg.Trim()
                if ($t -and ($t -notmatch "^GpuPreference=")) { $parts += $t }
            }
        }
        $parts += ("GpuPreference=" + $Preference)
        $val = ($parts -join ";") + ";"
        New-ItemProperty -Path $GPU_PREF_REG -Name $ExePath -Value $val -PropertyType String -Force -ErrorAction Stop | Out-Null
        $Global:GpuPrefCache = $null      # 写后必须失效缓存，否则界面仍显示旧值
        return $true
    } catch {
        Write-Log ("设置显卡偏好失败(" + $ExePath + "): " + $_.Exception.Message)
        return $false
    }
}

function Clear-GpuPreference {
    param([string]$ExePath)
    # 关键：Remove-ItemProperty 在属性不存在时也不报错（配合 -ErrorAction SilentlyContinue），
    # 旧版直接 return $true 会让"已恢复 N 个程序"的计数虚高。必须先探测属性是否真的存在。
    try {
        if (-not (Test-Path $GPU_PREF_REG)) { return $false }
        $props = Get-ItemProperty -Path $GPU_PREF_REG -Name $ExePath -ErrorAction SilentlyContinue
        if ($null -eq $props) { return $false }          # 本来就没有偏好项，不算"已恢复"
        Remove-ItemProperty -Path $GPU_PREF_REG -Name $ExePath -ErrorAction Stop
        $Global:GpuPrefCache = $null      # 写后必须失效缓存
        return $true
    } catch {
        Write-Log ("清除显卡偏好失败(" + $ExePath + "): " + $_.Exception.Message)
        return $false
    }
}

function Test-IsExcluded {
    param([string]$ExePath)
    foreach ($pattern in $EXCLUDE_PATTERNS) {
        if ($ExePath -match [regex]::Escape($pattern)) { return $true }
    }
    return $false
}

function Get-RunningExeMap {
    $map = [ordered]@{}
    try {
        $procs = Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -and ($_.Path -like "*.exe") }
        foreach ($p in $procs) {
            $exePath = $p.Path
            if (-not $exePath) { continue }
            if ($map.Contains($exePath)) { continue }
            if (Test-IsExcluded -ExePath $exePath) { continue }
            $map[$exePath] = $p.ProcessName
        }
    } catch {
        Write-Log ("扫描运行中程序失败: " + $_.Exception.Message)
    }
    return $map
}

# 批量改之前先存原值，供「还原」使用
# 关键：已存在备份时绝不覆盖 —— 否则第二次操作会把"已被改过的值"当原始值存下来，
# 导致「还原」永远回不到最初状态。
function Save-GpuBackup {
    param([string[]]$Paths, [switch]$Force)
    if ((Test-GpuBackupExists) -and (-not $Force)) {
        $old = Get-GpuBackupInfo
        Write-Log ("已存在显卡偏好备份（" + $old.SavedAt + "），保留原始快照不覆盖")
        return @($old.Items).Count
    }
    $items = @()
    foreach ($p in $Paths) {
        $items += [PSCustomObject]@{ Path = $p; Value = (Get-GpuPreference -ExePath $p) }
    }
    $obj = [PSCustomObject]@{
        SavedAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        Items   = @($items)
    }
    try {
        Write-TextFileSafe -Path $GPU_BACKUP_PATH -Text ($obj | ConvertTo-Json -Depth 4) | Out-Null
        Write-Log ("已备份 " + $items.Count + " 个程序的显卡偏好")
        return $items.Count
    } catch {
        Write-Log ("备份显卡偏好失败: " + $_.Exception.Message)
        return 0
    }
}

function Test-GpuBackupExists { return (Test-Path -LiteralPath $GPU_BACKUP_PATH) }

function Get-GpuBackupInfo {
    try {
        if (-not (Test-Path -LiteralPath $GPU_BACKUP_PATH)) { return $null }
        $obj = (Read-TextFileSafe -Path $GPU_BACKUP_PATH | ConvertFrom-Json)
        if (-not $obj -or -not $obj.Items) { return $null }
        return $obj
    } catch { return $null }
}

function Clear-GpuBackup {
    try {
        if (Test-Path -LiteralPath $GPU_BACKUP_PATH) {
            Remove-Item -LiteralPath $GPU_BACKUP_PATH -Force -ErrorAction Stop
            Write-Log "已清除显卡偏好备份"
            return $true
        }
    } catch { Write-Log ("清除备份失败: " + $_.Exception.Message) }
    return $false
}

function Restore-GpuBackup {
    $obj = Get-GpuBackupInfo
    if (-not $obj) { return 0 }
    $n = 0
    $fail = 0
    foreach ($it in @($obj.Items)) {
        if (-not $it -or -not $it.Path) { continue }
        $ok = $false
        if ([string]::IsNullOrEmpty($it.Value)) {
            # 原值本来就是"无偏好"，删掉即还原。Clear-GpuPreference 现在会如实返回是否存在
            $ok = Clear-GpuPreference -ExePath $it.Path
        } else {
            try {
                Ensure-GpuRegKey
                New-ItemProperty -Path $GPU_PREF_REG -Name $it.Path -Value $it.Value -PropertyType String -Force -ErrorAction Stop | Out-Null
                $ok = $true
            } catch { }
        }
        if ($ok) { $n++ } else { $fail++ }
    }
    $Global:GpuPrefCache = $null      # 整批写完统一失效缓存
    Write-Log ("已按备份还原 " + $n + " 个程序的显卡偏好（备份时间 " + $obj.SavedAt + "）" +
               $(if ($fail -gt 0) { "，其中 " + $fail + " 项本来就没有偏好项或写入失败" } else { "" }))
    return $n
}

function Set-AllRunningGpuPreference {
    param([int]$Preference)
    $map = Get-RunningExeMap
    $paths = @($map.Keys)
    if ($paths.Count -eq 0) { return 0 }
    Save-GpuBackup -Paths $paths | Out-Null
    $n = 0
    foreach ($p in $paths) {
        if (Set-GpuPreference -ExePath $p -Preference $Preference) { $n++ }
    }
    Write-Log ("已把 " + $n + " 个运行中程序设为显卡偏好 " + $Preference + "（原值见 GPU偏好备份.json）")
    return $n
}

# ============================================================
#  存储感知（01=总开关 04=临时文件 08=回收站 256=回收站天数）
#  下载文件夹清理(32/512)默认不动：会删 Downloads 里的旧文件
# ============================================================
function Enable-StorageSense {
    try {
        $path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy"
        if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
        $vals = [ordered]@{ "01" = 1; "04" = 1; "08" = 1; "256" = 30 }
        foreach ($k in $vals.Keys) {
            New-ItemProperty -Path $path -Name $k -PropertyType DWord -Value $vals[$k] -Force | Out-Null
        }
        Write-Log "存储感知已开启：临时文件 + 回收站(30天)；下载文件夹清理保持原状"
        return $true
    } catch {
        Write-Log ("存储感知设置失败: " + $_.Exception.Message)
        return $false
    }
}

function Disable-StorageSense {
    # 只关总开关与两个清理项，保留"下载文件夹"相关原值不动
    try {
        $path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy"
        if (-not (Test-Path $path)) { return $true }
        foreach ($k in @("01", "04", "08")) {
            New-ItemProperty -Path $path -Name $k -PropertyType DWord -Value 0 -Force | Out-Null
        }
        Write-Log "存储感知已关闭（回收站天数设置保留）"
        return $true
    } catch {
        Write-Log ("关闭存储感知失败: " + $_.Exception.Message)
        return $false
    }
}

function Get-StorageSenseState {
    try {
        $path = "HKCU:\Software\Microsoft\Windows\CurrentVersion\StorageSense\Parameters\StoragePolicy"
        $v = (Get-ItemProperty -Path $path -ErrorAction SilentlyContinue)."01"
        return ($v -eq 1)
    } catch { return $false }
}

# ============================================================
#  显卡占用采集
# ============================================================
function Get-GpuAdapterLuidMap {
    # 适配器清单开机后不变 → 缓存（每次显卡占用采集都重枚举注册表是纯浪费）
    if ($null -ne $Global:GpuLuidMapCache) { return $Global:GpuLuidMapCache }
    # 注册表里 LUID 的真实存储形态：单个 QWord 类型的 AdapterLuid（不是 HighPart/LowPart 两个字段）
    # 计数器实例名里是 luid_0x<high>_0x<low> 的高低 32 位拆分形式，这里统一拆出来比对
    $map = @()
    try {
        foreach ($k in @(Get-ChildItem "HKLM:\SOFTWARE\Microsoft\DirectX" -ErrorAction SilentlyContinue)) {
            $props = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
            if (-not $props.Description) { continue }

            $hi = $null; $lo = $null
            if ($null -ne $props.AdapterLuid) {
                # 标准形态：QWord
                $luid = [uint64]$props.AdapterLuid
                $hi = [uint32](($luid -shr 32) -band 0xFFFFFFFF)
                $lo = [uint32]($luid -band 0xFFFFFFFF)
            } elseif ($null -ne $props.AdapterLuidHighPart) {
                # 兼容形态：个别驱动会拆成两个 DWORD
                $hi = [uint32]$props.AdapterLuidHighPart
                $lo = [uint32]$props.AdapterLuidLowPart
            } else { continue }

            $map += [PSCustomObject]@{
                Description = [string]$props.Description
                LuidHigh    = $hi
                LuidLow     = $lo
            }
        }
    } catch { }
    $Global:GpuLuidMapCache = @($map)
    return $Global:GpuLuidMapCache
}

function Get-GpuUsageRaw {
    # 纯数据采集，不碰 UI、不依赖任何脚本级变量 —— 可在后台 Runspace 里安全执行
    param([int]$SampleCount = 3)
    $result = @()
    $adapterMap = Get-GpuAdapterLuidMap
    # 注意：PowerShell 变量名大小写不敏感，$samples 与参数 $SampleCount 若是同名会互相覆盖，
    # 这里统一用 $counterResult 承接，避免把参数冲掉导致 -MaxSamples 收到数组
    $counterResult = Get-Counter -Counter "\GPU Engine(*)\Utilization Percentage" -SampleInterval 1 -MaxSamples $SampleCount -ErrorAction Stop
    $n = [Math]::Max($SampleCount, 1)

    # key = pid|luidHigh|luidLow，按引擎类型分别累加
    $usage = @{}
    foreach ($sample in $counterResult.CounterSamples) {
        if ($sample.InstanceName -match "pid_(\d+)_luid_0x([0-9A-Fa-f]+)_0x([0-9A-Fa-f]+)_.*engtype_([A-Za-z0-9_]+)$") {
            $key = $matches[1] + "|" + $matches[2] + "|" + $matches[3]
            $eng = $matches[4].ToLowerInvariant()
            if (-not $usage.ContainsKey($key)) { $usage[$key] = @{ Total = 0.0; Types = @{} } }
            $v = [double]$sample.CookedValue
            $usage[$key].Total += $v
            if (-not $usage[$key].Types.ContainsKey($eng)) { $usage[$key].Types[$eng] = 0.0 }
            $usage[$key].Types[$eng] += $v
        }
    }

    foreach ($key in $usage.Keys) {
        $parts = $key -split "\|"
        $procId = [int]$parts[0]
        $lh = [Convert]::ToUInt32($parts[1], 16)
        $ll = [Convert]::ToUInt32($parts[2], 16)
        $avg = [math]::Round(($usage[$key].Total / $n), 1)
        if ($avg -le 0) { continue }

        $gpuName = "未知显卡"
        foreach ($a in $adapterMap) {
            if ($a.LuidHigh -eq $lh -and $a.LuidLow -eq $ll) { $gpuName = $a.Description; break }
        }

        # 找出占用最高的引擎类型，用于判断负载性质（3d=游戏渲染 / compute=AI 计算 / videodecode=视频）
        $topType = ""; $topVal = -1.0
        foreach ($t in $usage[$key].Types.Keys) {
            $tv = [math]::Round(($usage[$key].Types[$t] / $n), 1)
            if ($tv -gt $topVal) { $topVal = $tv; $topType = $t }
        }

        $procName = "(已退出)"; $exePath = ""
        try {
            $proc = Get-Process -Id $procId -ErrorAction SilentlyContinue
            if ($proc) { $procName = $proc.ProcessName; $exePath = $proc.Path }
        } catch { }

        $result += [PSCustomObject]@{
            ProcessName  = $procName
            Pid_         = $procId
            ExePath      = $exePath
            GpuName      = $gpuName
            UsagePercent = $avg
            EngineType   = $topType
            EngineDetail = (($usage[$key].Types.Keys | Sort-Object { -$usage[$key].Types[$_] } | ForEach-Object {
                                $_ + " " + [math]::Round(($usage[$key].Types[$_] / $n), 1) + "%"
                            }) -join " · ")
        }
    }
    return @($result | Sort-Object -Property UsagePercent -Descending)
}

# 异步采集：在后台 Runspace 里跑 Get-Counter，UI 线程不再被卡住
# Get-Counter 每次要 1~3 秒，同步执行会让窗口"未响应"。这里把纯数据函数丢到后台，
# 用 Timer 在 UI 线程轮询完成状态，拿到结果再填充列表。
function Start-GpuUsageAsync {
    param($ListView, $StatusLabel, [int]$SampleCount = 3)
    $state = [PSCustomObject]@{
        Done = $false; Data = $null; Error = ""
        Timer = $null; PS = $null; RS = $null; Handle = $null
        ListView = $ListView; StatusLabel = $StatusLabel
        Started = (Get-Date)
    }

    try {
        $rs = [runspacefactory]::CreateRunspace()
        # 必须是 MTA（默认）。STA 会让 Get-Counter 死锁 —— 它内部的 PDH/WMI 调用需要 MTA。
        $rs.ApartmentState = "MTA"
        $rs.ThreadOptions = "ReuseThread"
        $rs.Open()
        $ps = [powershell]::Create()
        $ps.Runspace = $rs
        # 把纯数据函数定义注入后台会话（它们不依赖任何脚本级变量）
        # 关键：.Definition 返回的是"函数体"而非完整 function 声明，直接裸拼会被当普通语句执行，
        # 导致被调函数根本没定义。必须显式补回 function 头尾。
        $defs = @(
            "function Get-GpuAdapterLuidMap {" + (Get-Command Get-GpuAdapterLuidMap).Definition + "}"
            "function Get-GpuUsageRaw {" + (Get-Command Get-GpuUsageRaw).Definition + "}"
        ) -join "`r`n`r`n"
        [void]$ps.AddScript($defs + "`r`nGet-GpuUsageRaw -SampleCount " + $SampleCount)
        $handle = $ps.BeginInvoke()
        $state.PS = $ps; $state.RS = $rs
        $state.Handle = $handle
    } catch {
        $state.Error = $_.Exception.Message
        $state.Done = $true
        return $state
    }

    $timer = New-Object System.Windows.Forms.Timer
    $timer.Interval = 150
    $state.Timer = $timer
    # 必须在启动 Timer 前就挂到全局：Tick 里靠 $Global:GpuAsyncState 拿状态，
    # 若等函数返回后再赋值，极端情况下第一次 Tick 会读到空值
    $Global:GpuAsyncState = $state
    $timer.Add_Tick({
        $st = $Global:GpuAsyncState
        if (-not $st) { return }
        if (-not $st.Handle.IsCompleted) {
            # 首次冷启动 PDH 计数器要十几秒，给出已等待时间避免用户以为卡死
            $el = [int]((Get-Date) - $st.Started).TotalSeconds
            if ($el -ge 3) {
                try {
                    $st.StatusLabel.Text = "● 正在检测…（首次使用需初始化性能计数器，已等待 " + $el + " 秒，窗口可正常操作）"
                } catch { }
            }
            # 60 秒兜底：性能计数器异常时不能无限等下去
            if ($el -ge 60) {
                try { if ($st.PS) { $st.PS.Stop() } } catch { }
                $st.Error = "检测超时（60 秒），性能计数器可能不可用"
                try { if ($st.Timer) { $st.Timer.Stop(); $st.Timer.Dispose() } } catch { }
                $st.Timer = $null
                try { $st.PS.Dispose() } catch { }
                try { $st.RS.Dispose() } catch { }
                $st.PS = $null; $st.RS = $null
                $st.Done = $true
                $Global:GpuAsyncState = $null
                try {
                    $st.StatusLabel.Text = "○ " + $st.Error
                    $st.StatusLabel.ForeColor = $Global:T.Warn
                    Write-Log ("采集显卡占用超时: " + $st.Error)
                } catch { }
            }
            return
        }
        try {
            $out = $st.PS.EndInvoke($st.Handle)
            $st.Data = @($out | Where-Object { $_ -ne $null })
            if ($st.PS.Streams.Error.Count -gt 0) {
                $st.Error = ($st.PS.Streams.Error | ForEach-Object { $_.Exception.Message }) -join "; "
            }
        } catch {
            $st.Error = $_.Exception.Message
        } finally {
            try { $st.PS.Dispose() } catch { }
            try { $st.RS.Dispose() } catch { }
            $st.PS = $null; $st.RS = $null
            $st.Done = $true
            try { if ($st.Timer) { $st.Timer.Stop(); $st.Timer.Dispose() } } catch { }
            $st.Timer = $null
            $Global:GpuAsyncState = $null
            # 回到 UI 线程填充列表
            try {
                if ($st.Error) {
                    $st.StatusLabel.Text = "○ 检测失败：" + $st.Error
                    $st.StatusLabel.ForeColor = $Global:T.Warn
                    Write-Log ("采集显卡占用失败: " + $st.Error)
                } else {
                    Render-GpuUsage -ListView $st.ListView -StatusLabel $st.StatusLabel -Data $st.Data
                }
            } catch { }
        }
    })
    $timer.Start()
    return $state
}

function Render-GpuUsage {
    param($ListView, $StatusLabel, $Data)
    $ListView.Items.Clear()
    # 每次重检都从空图片列表重建（旧版只增不减，反复检测会攒下成百张无人用的图标句柄）
    if ($Global:UsageImgList) {
        try { $Global:UsageImgList.Images.Clear() } catch { }
    }
    $ListView.SmallImageList = $Global:UsageImgList
    if ($null -eq $Data) {
        $StatusLabel.Text = "○ 本机不支持该性能计数器，无法检测"
        $StatusLabel.ForeColor = $Global:T.Faint
    } elseif (@($Data).Count -eq 0) {
        $StatusLabel.Text = "○ 此刻没有程序在使用 GPU"
        $StatusLabel.ForeColor = $Global:T.Faint
    } else {
        $sampleTime = Get-Date -Format "HH:mm:ss"
        $StatusLabel.Text = "● 检测完成（" + $sampleTime + " 采样），共 " + @($Data).Count + " 个程序正在使用 GPU（占用率为各类引擎合计）"
        $StatusLabel.ForeColor = $Global:T.Saver
        foreach ($row in $Data) {
            $pref = if ($row.ExePath) { Get-GpuPreferenceLabel -ExePath $row.ExePath } else { "-" }
            $eng = if ($row.EngineType) { $row.EngineType } else { "-" }
            # 中文可读名（人工映射 > 版本信息 > 进程名）
            $dn = Get-AppDisplayName -ExePath $row.ExePath -ProcName $row.ProcessName
            # ListViewItem 没有 6 参数重载：必须先建空项再逐个 Add 子项
            $item = New-Object System.Windows.Forms.ListViewItem([string]$dn.Name)
            $item.Tag = [string]$row.ExePath   # 双击跳转显卡管理器时按此定位
            $bmp = Get-ExeIcon -ExePath $row.ExePath
            if ($bmp -and $Global:UsageImgList) {
                # Images.Add() 返回 void，必须 Add 后用 Count-1 取索引；
                # 直接赋值会把 ImageIndex 设成 0，所有行都显示同一个图标。
                try {
                    [void]$Global:UsageImgList.Images.Add($bmp)
                    $item.ImageIndex = $Global:UsageImgList.Images.Count - 1
                } catch { }
                # 不要在 Add 后 Dispose：ImageList 延迟到句柄创建时才读取 Bitmap，
                # 提前释放会让 CreateHandle 抛"参数无效"。
            }
            $subProc = $item.SubItems.Add([string]$row.ProcessName)
            $subPid  = $item.SubItems.Add([string]$row.Pid_)
            $subGpu  = $item.SubItems.Add([string]$row.GpuName)
            $subPct  = $item.SubItems.Add(([string]$row.UsagePercent + "%"))
            $subEng  = $item.SubItems.Add([string]$eng)
            $subPref = $item.SubItems.Add([string]$pref)
            $item.UseItemStyleForSubItems = $false
            try {
                $subProc.ForeColor = $Global:T.Faint
                $subProc.Font = $Global:F.Tiny
                $subPid.ForeColor  = $Global:T.Faint
                $subEng.ForeColor  = $Global:T.Sub
                $subPref.ForeColor = switch ($pref) {
                    "集显(省电)"   { $Global:T.Saver }
                    "独显(高性能)" { $Global:T.Game }
                    default        { $Global:T.Faint }
                }
                # 显卡名过长时缩略，完整名放 tooltip
                if ($row.GpuName -and $row.GpuName.Length -gt 24) { $subGpu.Text = $row.GpuName.Substring(0, 23) + "…" }
            } catch { }
            $tipParts = @("进程名：" + $row.ProcessName)
            if ($dn.Detail)      { $tipParts += "厂商：" + $dn.Detail }
            if ($row.GpuName)     { $tipParts += "显卡：" + $row.GpuName }
            if ($row.ExePath)     { $tipParts += "路径：" + $row.ExePath }
            if ($row.EngineDetail) { $tipParts += "引擎明细：" + $row.EngineDetail }
            if ($tipParts.Count -gt 0) { $item.ToolTipText = ($tipParts -join "`r`n") }
            # 占用率越高行文字越醒目
            if ($row.UsagePercent -ge 30) { $item.ForeColor = $Global:T.Game; $subPct.ForeColor = $Global:T.Game }
            elseif ($row.UsagePercent -ge 10) { $item.ForeColor = $Global:T.Gold; $subPct.ForeColor = $Global:T.Gold }
            [void]$ListView.Items.Add($item)
        }
    }
}

# ============================================================
#  界面构件
# ============================================================
$Global:UI = @{}

# ============================================================
#  统一确认小窗（替代散落各处的原生 MessageBox，深色模式下不再是亮闪闪的白框）
#  用法：Show-Confirm -Title "标题" -Message "正文" [-Buttons @("是","否")] [-Icon "chip"] [-Accent <Color>]
#  返回被点按钮的文字；点 X 或 Esc 返回 $null
# ============================================================
function Show-Confirm {
    param([string]$Title, [string]$Message, [string[]]$Buttons = @("确定"), $Accent, [string]$Icon = "chip")
    $T = $Global:T
    if (-not $Accent) { $Accent = $T.AI }
    $form = New-Object System.Windows.Forms.Form
    $form.Text = $Title
    $form.FormBorderStyle = "FixedDialog"
    $form.MaximizeBox = $false; $form.MinimizeBox = $false
    $form.StartPosition = "CenterParent"
    $form.BackColor = $T.Bg
    $form.ForeColor = $T.Text
    $form.Font = $Global:F.Sub
    $form.AutoScaleMode = "None"
    $form.KeyPreview = $true
    $form.ClientSize = New-Object System.Drawing.Size((P 440), (P 200))

    # 自绘卡片背景：图标块 + 正文（含自动换行）
    $card = New-Object System.Windows.Forms.Panel
    $card.Location = New-Object System.Drawing.Point((P 16), (P 14))
    $card.Size = New-Object System.Drawing.Size((P 408), (P 124))
    $card.BackColor = $T.Bg
    $card.Anchor = "Top,Left,Right"
    Enable-DoubleBuffer -Control $card
    $card.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T2 = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        $cw = $s.Width - (P 4); $ch = $s.Height - (P 7)
        Draw-CardShadow $g (P 2) (P 1) $cw $ch (P 12) 2
        $path = New-RoundPath (P 2) (P 1) $cw $ch (P 12)
        $b = New-Object System.Drawing.SolidBrush($T2.Card)
        $g.FillPath($b, $path); $b.Dispose()
        $pen = New-Object System.Drawing.Pen((WithAlpha $s.Tag.Accent 120), [float](P 1))
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
        $tile = P 36
        $tp = New-RoundPath (P 14) (P 14) $tile $tile (P 11)
        $tb = New-Object System.Drawing.SolidBrush($s.Tag.Accent)
        $g.FillPath($tb, $tp); $tb.Dispose(); $tp.Dispose()
        Draw-IconByName $g $s.Tag.Icon ((P 14) + $tile / 2) ((P 14) + $tile / 2) (P 19) (Get-OnAccentColor $s.Tag.Accent $T2)
        $rect = New-Object System.Drawing.Rectangle ((P 62)), (P 12), ($cw - (P 76)), ($ch - (P 24))
        $flags = $TF_LEFT -bor [System.Windows.Forms.TextFormatFlags]::WordBreak
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Tag.Message, $Global:F.Sub, $rect, $T2.Text, $flags)
    })
    $card.Tag = [PSCustomObject]@{ Message = $Message; Accent = $Accent; Icon = $Icon }
    $form.Controls.Add($card)

    $btnW = P 104; $btnH = P 34; $btnGap = P 10
    $totalW = $Buttons.Count * $btnW + ($Buttons.Count - 1) * $btnGap
    $x = [int](($form.ClientSize.Width - $totalW) / 2)
    $y = $form.ClientSize.Height - (P 50)
    foreach ($label in $Buttons) {
        $btn = New-GhostButton -Parent $form -Text $label -X $x -Y $y -W $btnW -H $btnH -OnClick {
            $form.Tag.Result = $this.AccessibleName
            $form.Close()
        }
        $x += $btnW + $btnGap
    }
    $form.Tag = [PSCustomObject]@{ Result = $null }
    $form.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $s.Tag.Result = $null; $s.Close() }
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $s.Tag.Result = $Buttons[0]; $s.Close() }
    })
    $form.Add_Shown({
        try {
            Set-TitleBarTheme -Form $this -Dark $Global:T.DarkTitle
            Set-WindowRounded -Form $this
        } catch { }
        try { foreach ($c in $this.Controls) { if ($c -is [System.Windows.Forms.Button]) { $c.Focus(); break } } } catch { }
    })
    [void]$form.ShowDialog()
    return $form.Tag.Result
}

# ============================================================
#  列表通用：可点击表头排序（数值列按数字排，其余按文本排）
# ============================================================
function Add-ListViewSorting {
    param($ListView)
    $ListView.HeaderStyle = "Clickable"
    $ListView.Tag = [PSCustomObject]@{ SortCol = -1; Ascending = $true }
    $ListView.Add_ColumnClick({
        param($s, $e)
        try {
            $col = $e.Column
            $asc = $true
            if ($s.Tag.SortCol -eq $col) { $asc = -not $s.Tag.Ascending }
            $s.Tag.SortCol = $col; $s.Tag.Ascending = $asc
            $items = @()
            foreach ($it in $s.Items) { $items += $it }
            $sorted = $items | Sort-Object -Property @{ Expression = {
                $txt = [string]$_.SubItems[$col].Text
                # 占用率列是 "12.3%" 形式，优先按数字排，否则退回文本
                $num = 0.0
                if ([double]::TryParse(($txt -replace '[^0-9.\-]', ''), [ref]$num)) { $num } else { $txt }
            } } -Ascending:$asc
            $s.BeginUpdate()
            try {
                $s.Items.Clear()
                foreach ($it in $sorted) { [void]$s.Items.Add($it) }
            } finally { $s.EndUpdate() }
        } catch { }
    })
}
