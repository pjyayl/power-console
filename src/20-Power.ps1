function Write-Log {
    param([string]$Message)
    $line = "[" + (Get-Date -Format "yyyy-MM-dd HH:mm:ss") + "] " + $Message
    try {
        $fi = Get-Item -LiteralPath $LOG_PATH -ErrorAction SilentlyContinue
        # 阈值 256KB：超过后保留最近 500 行，统一用无 BOM 的 Write-TextFileSafe 写回
        # （旧版用 Set-Content -Encoding UTF8 会带 BOM，与追加写入的编码不一致）
        if ($fi -and $fi.Length -gt 256KB) {
            $lines = @(Get-Content -LiteralPath $LOG_PATH -Encoding UTF8 -ErrorAction SilentlyContinue)
            if ($lines.Count -gt 500) {
                $keep = $lines[-500..-1]
                Write-TextFileSafe -Path $LOG_PATH -Text (($keep -join "`r`n") + "`r`n") | Out-Null
            }
        }
    } catch { }
    # FileShare.ReadWrite：别的实例（或同步客户端）占着文件时也能追加
    try {
        $fs = New-Object System.IO.FileStream($LOG_PATH, [System.IO.FileMode]::Append, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
        $enc = New-Object System.Text.UTF8Encoding($false)
        $sw = New-Object System.IO.StreamWriter($fs, $enc)
        $sw.WriteLine($line)
        $sw.Flush(); $sw.Dispose(); $fs.Dispose()
    } catch { }
}

function Read-LogTail {
    param([int]$Count = 300)
    try {
        if (-not (Test-Path -LiteralPath $LOG_PATH)) { return @() }
        $lines = @(Get-Content -LiteralPath $LOG_PATH -Encoding UTF8 -ErrorAction SilentlyContinue)
        if ($lines.Count -gt $Count) { return $lines[-$Count..-1] }
        return $lines
    } catch { return @() }
}

# ---------- 系统状态 ----------
function Test-IsAdmin {
    try {
        $id = [Security.Principal.WindowsIdentity]::GetCurrent()
        $p = New-Object Security.Principal.WindowsPrincipal($id)
        return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    } catch { return $false }
}

function Test-HasBattery {
    # 走 GetSystemPowerStatus（BatteryFlag=128 表示无电池）：本地 API 毫秒级。
    # 旧版查 Win32_Battery 走 WMI，每次启动要多等一两秒，而这个状态整场运行不会变，缓存结果。
    # 注意布尔缓存不能用 -ne $null 判断（$false 是假值，PowerShell if 里会被当没探到）——用哨兵对象比对引用
    if ($Global:HasBatteryCache -is [bool]) { return $Global:HasBatteryCache }
    $Global:HasBatteryCache = $false
    try {
        $s = New-Object NativeApi+SPS
        if ([NativeApi]::GetSystemPowerStatus([ref]$s)) {
            $Global:HasBatteryCache = ($s.BatteryFlag -ne 128)
        }
    } catch { }
    return $Global:HasBatteryCache
}

function Get-GpuList {
    # 显示适配器是开机装好的硬件，整场运行不变 → 全局缓存（旧版每次刷新状态都走一遍 WMI，
    # Win32_VideoController 在部分机器上要十几秒，等于点一次模式就卡一次）
    if ($null -ne $Global:GpuListCache) { return $Global:GpuListCache }
    $all = @()
    try {
        # 从显示类驱动注册表读 DriverDesc：毫秒级，避开 WMI 的慢路径
        $classKey = "HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}"
        foreach ($k in @(Get-ChildItem -LiteralPath $classKey -ErrorAction SilentlyContinue)) {
            $desc = [string](Get-ItemProperty -LiteralPath $k.PSPath -Name DriverDesc -ErrorAction SilentlyContinue).DriverDesc
            if ($desc) { $all += $desc }
        }
    } catch { }
    # 虚拟显示器（GameViewer/Mirror/Indirect/RemoteFX 之类）不参与展示，只放工具提示
    $real = @($all | Where-Object { $_ -notmatch "Virtual|GameViewer|Mirror|Indirect|Remote|Basic Render" })
    $result = if ($real.Count -gt 0) { $real } else { $all }
    $Global:GpuListCache = @($result)
    return $Global:GpuListCache
}

# ---------- powercfg 封装 ----------
$GUID_HIGHPERF   = "8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"
$GUID_POWERSAVER = "a1841308-3541-4fab-bc81-f71556f20b4a"
$GUID_BALANCED   = "381b4222-f694-41f0-9685-ff5bb260df2e"

$GUID_SUB_WIRELESS    = "19cbb8fa-5279-450e-9fac-8a3d5fedd0c1"
$GUID_SET_WIRELESSPM  = "12bbebe6-58d6-4636-95bb-3217ef867c1a"
$GUID_SUB_PCIEXPRESS  = "501a4d13-42af-4429-9fd1-a8218c268e20"
$GUID_SET_PCIE_ASPM   = "ee12f906-d277-404b-b6da-e5fa1a576df5"

# 分组/设置的固定 GUID（别名 SUB_USB 等在本机会报"参数无效"，一律用 GUID）
$GUID_SUB_PROC       = "54533251-82be-4824-96c1-47b60b740d00"
$GUID_SET_THROTTLEMIN= "893dee8e-2bef-41e0-89c6-b55d0929964c"
$GUID_SET_THROTTLEMAX= "bc5038f7-23e0-4960-96da-33abaf5935ec"
$GUID_SET_PERFBOOST  = "be337238-0d82-4146-a960-4f3749d470c7"
$GUID_SET_PERFEPP     = "36687f9e-e3a5-4dbf-b1dc-15eb381c6863"   # 能效偏好：0=性能优先 100=最省电
$GUID_SUB_VIDEO      = "7516b95f-f776-4464-8c53-06167f40cc99"
$GUID_SET_VIDEOIDLE  = "3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e"
$GUID_SUB_SLEEP      = "238c9fa8-0aad-41ed-83f4-97be242c8f20"
$GUID_SET_STANDBYIDLE= "29f6c1db-86da-48c5-9fdb-f2b67b1f44da"
$GUID_SUB_DISK       = "0012ee47-9041-4b5d-9b77-535fba8b1442"
$GUID_SET_DISKIDLE   = "6738e2c4-e8a5-4a42-b16a-e040e769756e"
$GUID_SUB_USB        = "2a737441-1930-4402-8d77-b2bebba308a3"
$GUID_SET_USBSUSPEND = "48e6b7a6-50f5-4782-a5d4-53bb8f07e226"
$GUID_SUB_BATTERY    = "e73a048d-bf27-4f12-9731-8b2076e8891f"
$GUID_SUB_BUTTONS     = "4f971e89-eebd-4455-a8de-9e59040e7347"   # 电源按钮和盖子
$GUID_SUB_DESKTOP_BG  = "0d7dbae2-4294-402a-ba8e-26777e8488cd"   # 桌面背景设置
$GUID_SUB_MULTIMEDIA  = "9596fb26-9850-41fd-ac3e-f7c3c00afd4b"   # 多媒体设置
$GUID_SUB_INTEL_GFX   = "44f3beca-a7c0-460e-9df2-bb8b99e0cba6"   # Intel(R) 显卡电源策略
$GUID_SET_INTEL_GFX   = "3619c3f2-afb2-4afc-b0e9-e7fef372de36"   # 0=最长续航 1=平衡 2=最高性能
$GUID_SET_LENOVO_PME  = "71042a74-67c5-4a2d-9f50-dbf79f9e4899"   # Lenovo 电源策略事件 0=未定义 1=High 2=省电
$GUID_SET_LIDACTION   = "5ca83367-6e45-459f-a27b-476b1d01c936"   # 合盖动作 0=不动作 1=睡眠 2=休眠 3=关机
$GUID_SET_PBUTTON     = "7648efa3-dd9c-4e3e-b566-50f929386280"   # 电源按钮动作
$GUID_SET_SBUTTON     = "96996bc0-ad50-47ec-923b-6f41874dd9eb"   # 睡眠按钮动作
$GUID_SET_HIBERNATE   = "9d7815a6-7ee4-497e-8888-515a05f02364"   # 在此时间后休眠
$GUID_SET_BRIGHTNESS  = "aded5e82-b909-4619-9949-f5d71dac0bcb"   # 显示器亮度 0-100
$GUID_SET_RTCWAKE     = "bd3b718a-0680-4d9d-8ab2-e1d2b4ac806d"   # 允许使用唤醒定时器
$GUID_SET_BATCRITLEVEL  = "9a66d8d7-4ff7-4ef9-b5a2-5a326ca2a469" # 关键电池电量水平 %
$GUID_SET_BATCRITACTION = "637ea02f-bbcb-4015-8e2c-a1c7b9c0b546" # 关键级别电池操作 0=不动作 1=睡眠 2=休眠 3=关机
$GUID_SET_VIDEOPLAYBACK  = "34c7b99f-9a6d-4b3c-8dc7-b6693b78cef4" # 播放视频时 0=质量 1=均衡 2=节能
$GUID_SET_SLIDESHOW     = "309dce9b-bef4-4119-9921-a851fb12f0f4"  # 桌面幻灯片 0=可用 1=暂停
$GUID_SET_BATLOW     = "8183ba9a-e910-48da-8769-14ae6dc1170a"
$GUID_SET_BATACTION  = "d8742dcb-3e6a-4b3c-b3fe-374623cdcf06"

function Invoke-PowerCfg {
    param([string[]]$CfgArgs, [string]$Desc = "")
    try {
        $out = & powercfg.exe @CfgArgs 2>&1
        if ($LASTEXITCODE -ne 0) {
            $script:FailCount++
            Write-Log ("失败(" + $Desc + "): powercfg " + ($CfgArgs -join " ") + " -> " + (($out | Out-String).Trim()))
            return $false
        }
        return $true
    } catch {
        $script:FailCount++
        Write-Log ("异常(" + $Desc + "): powercfg " + ($CfgArgs -join " ") + " -> " + $_.Exception.Message)
        return $false
    }
}

# 一次设置项写入：先读注册表现状，与目标值相等的那一侧跳过，不白起 powercfg 子进程
# （一次切模式约四五十次 spawn，重复应用同一模式时大半写入都是冗余的）
# 注意两坑：①$null 在数组展开时会被吞掉，少给 powercfg 一个参数直接报错；
# ②[string] 参数绑整数 0 时……实测绑进来是空字符串（PowerShell 对 [string]$null 的怪癖）。
# 所以数值参数不声明类型、原样接收，null 与 0 都能正确区分；函数内只拼真实存在的参数。
function Invoke-PowerCfgSetting {
    param([string]$SchemeGuid, [string]$SubGuid, [string]$SetGuid, $AcValue, $DcValue, [string]$Desc = "")
    $acCur = $null; $dcCur = $null
    try {
        $props = Get-ItemProperty -LiteralPath ("HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\$SchemeGuid\$SubGuid\$SetGuid") -ErrorAction Stop
        $acCur = $props.ACSettingIndex; $dcCur = $props.DCSettingIndex
    } catch { }
    $ok = $true
    if ($null -ne $AcValue -and "$acCur" -ne "$AcValue") {
        $argsList = [string[]]@("/setacvalueindex", $SchemeGuid, $SubGuid, $SetGuid, "$AcValue")
        $ok = (Invoke-PowerCfg -CfgArgs $argsList -Desc ("AC " + $Desc)) -and $ok
    }
    if ($null -ne $DcValue -and "$dcCur" -ne "$DcValue") {
        $argsList = [string[]]@("/setdcvalueindex", $SchemeGuid, $SubGuid, $SetGuid, "$DcValue")
        $ok = (Invoke-PowerCfg -CfgArgs $argsList -Desc ("DC " + $Desc)) -and $ok
    }
    return $ok
}

# 电源方案清单：powercfg /list 只列"界面上可见"的方案（本机被隐藏得只剩平衡），
# 必须读注册表才能拿全量，否则复制出来的方案检测不到。
function Get-SchemeGuids {
    # 运行期 memo：一次启动内方案 GUID 集合不变（新建的方案由 Get-WorkScheme 显式失效缓存）
    if ($null -ne $Global:SchemeGuidsCache) { return $Global:SchemeGuidsCache }
    try {
        $all = @(Get-ChildItem "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes" -ErrorAction SilentlyContinue |
                 Select-Object -ExpandProperty PSChildName)
        # 只保留合法 GUID 形态，排除 OEM 可能写入的非方案键
        $found = @($all | Where-Object { $_ -match '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' })
    } catch { $found = @() }
    $Global:SchemeGuidsCache = @($found)
    return $Global:SchemeGuidsCache
}

function Get-ActiveSchemeGuid {
    try {
        $out = (& powercfg.exe /getactivescheme 2>$null | Out-String)
        if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { return $matches[1] }
    } catch { }
    return ""
}

function Get-ActiveSchemeInfo {
    # 一次子进程同时拿 GUID 和名称。/getactivescheme 的输出形如：
    #   电源方案 GUID: 381b4222-f694-41f0-9685-ff5bb260df2e  (平衡)
    try {
        $out = (& powercfg.exe /getactivescheme 2>$null | Out-String)
        $g = ""; $n = ""
        if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { $g = $matches[1] }
        if ($out -match '\(([^\)]+)\)') { $n = $matches[1].Trim() }
        if (-not $n) { $n = "未知" }
        return [PSCustomObject]@{ Guid = $g; Name = $n }
    } catch {
        return [PSCustomObject]@{ Guid = ""; Name = "未知" }
    }
}

# 取（必要时创建）自己名下的方案副本，绝不动系统内置方案
function Get-WorkScheme {
    param([string]$Kind)
    $m = $Global:ModeCfg[$Kind]
    if (-not $m) { Write-Log ("未定义的模式: " + $Kind); return $null }
    $key  = $m.configKey
    $name = $m.schemeName
    $base = $GUID_HIGHPERF
    if ($m.baseScheme -eq "powersaver") { $base = $GUID_POWERSAVER }
    elseif ($m.baseScheme -eq "balanced") { $base = $GUID_BALANCED }

    $cur = $Global:Config.$key
    $all = Get-SchemeGuids
    if ($cur -and ($all -contains $cur)) { return $cur }

    # 直接解析 /duplicatescheme 的标准输出取新 GUID，比"前后 diff 注册表键"可靠
    # （diff 法在别的进程同时创建方案时会误取到别人的 GUID）
    $new = ""
    try {
        $out = (& powercfg.exe /duplicatescheme $base 2>&1 | Out-String)
        if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') {
            $new = $matches[1]
        }
    } catch { }

    if (-not $new) {
        Write-Log ("创建电源方案失败: " + $name + "（需要管理员权限？可右键以管理员身份运行）")
        return $null
    }
    $null = & powercfg.exe /changename $new $name 2>&1
    $Global:SchemeGuidsCache = $null     # 新方案已进注册表，清单缓存作废
    $Global:Config.$key = $new
    Save-Config $Global:Config
    Write-Log ("已创建自定义电源方案[" + $name + "] " + $new)
    return $new
}

# ---------- 三档模式 ----------
# ---------------------------------------------------------------
# 三档共用的"安全基线"
# 三个自定义方案虽然是从内置平衡复制来的，但 合盖/电源键/睡眠键/关键电量/亮度
# 这些键在复制后并不存在，缺键时由 Windows 默认值兜底、行为不可预期
# （历史现象：电池下亮度被拉满、合盖不睡、关键电量动作不明）。
# 所以每次切换模式都显式写一遍，让行为确定可查。
# ---------------------------------------------------------------

# ============================================================
#  modes.json 的符号名 → Windows 电源子组/设置 GUID
#  以后要加新参数，只需在这里加一行映射，再在 modes.json 里填值，不用改代码。
# ============================================================
$PWR_MAP = @{
    "PROC.MIN"          = @($GUID_SUB_PROC,        $GUID_SET_THROTTLEMIN)
    "PROC.MAX"          = @($GUID_SUB_PROC,        $GUID_SET_THROTTLEMAX)
    "PROC.BOOST"        = @($GUID_SUB_PROC,        $GUID_SET_PERFBOOST)
    "PROC.EPP"          = @($GUID_SUB_PROC,        $GUID_SET_PERFEPP)
    "VIDEO.TIMEOUT"     = @($GUID_SUB_VIDEO,       $GUID_SET_VIDEOIDLE)
    "VIDEO.BRIGHTNESS"  = @($GUID_SUB_VIDEO,       $GUID_SET_BRIGHTNESS)
    "SLEEP.TIMEOUT"     = @($GUID_SUB_SLEEP,       $GUID_SET_STANDBYIDLE)
    "SLEEP.HIBERNATE"   = @($GUID_SUB_SLEEP,       $GUID_SET_HIBERNATE)
    "SLEEP.RTCWAKE"     = @($GUID_SUB_SLEEP,       $GUID_SET_RTCWAKE)
    "DISK.TIMEOUT"      = @($GUID_SUB_DISK,        $GUID_SET_DISKIDLE)
    "WIRELESS.POWER"    = @($GUID_SUB_WIRELESS,    $GUID_SET_WIRELESSPM)
    "PCIE.ASPM"         = @($GUID_SUB_PCIEXPRESS,  $GUID_SET_PCIE_ASPM)
    "USB.SUSPEND"       = @($GUID_SUB_USB,         $GUID_SET_USBSUSPEND)
    "BUTTONS.LID"       = @($GUID_SUB_BUTTONS,     $GUID_SET_LIDACTION)
    "BUTTONS.POWER"     = @($GUID_SUB_BUTTONS,     $GUID_SET_PBUTTON)
    "BUTTONS.SLEEP"     = @($GUID_SUB_BUTTONS,     $GUID_SET_SBUTTON)
    "BATTERY.CRITLEVEL" = @($GUID_SUB_BATTERY,     $GUID_SET_BATCRITLEVEL)
    "BATTERY.CRITACTION"= @($GUID_SUB_BATTERY,     $GUID_SET_BATCRITACTION)
    "BATTERY.LOWLEVEL"  = @($GUID_SUB_BATTERY,     $GUID_SET_BATLOW)
    "BATTERY.LOWACTION" = @($GUID_SUB_BATTERY,     $GUID_SET_BATACTION)
    "DESKTOP.SLIDESHOW" = @($GUID_SUB_DESKTOP_BG,  $GUID_SET_SLIDESHOW)
    "MEDIA.VIDEOPLAYBACK" = @($GUID_SUB_MULTIMEDIA, $GUID_SET_VIDEOPLAYBACK)
    "OEM.INTEL_GFX"     = @($GUID_SUB_INTEL_GFX,   $GUID_SET_INTEL_GFX)
    "OEM.LENOVO_PM_EVENT" = @($GUID_SUB_BATTERY,   $GUID_SET_LENOVO_PME)
}

# 读 modes.json（含缓存：UI 里反复取标签时不再读盘）
function Load-ModeConfig {
    $cfg = [ordered]@{}
    try {
        if (Test-Path -LiteralPath $MODES_PATH) {
            $raw = Read-TextFileSafe -Path $MODES_PATH | ConvertFrom-Json
            foreach ($p in $raw.modes.PSObject.Properties) { $cfg[$p.Name] = $p.Value }
        }
    } catch {
        Write-Log ("读取 modes.json 失败，使用内置最简配置: " + $_.Exception.Message)
    }
    if ($cfg.Count -eq 0) {
        Write-Log "modes.json 缺失或为空，无法切换到任何模式"
    }
    return $cfg
}

# 硬件能力探测：OEM 专属项只在对应硬件上写，避免在别家机器上生成一堆死键。
# 两个判断各自独立缓存、按需探测：只有真要写 OEM 项时才查，-Status/-ProcList 等纯查询路径不付这个成本。
function Test-HwLenovo {
    if ($Global:HwLenovoCache -is [bool]) { return $Global:HwLenovoCache }
    $Global:HwLenovoCache = $false
    try {
        # 走 BIOS 注册表读厂商，避开 Win32_ComputerSystem 的 WMI 慢路径
        $bios = Get-ItemProperty -LiteralPath "HKLM:\HARDWARE\DESCRIPTION\System\BIOS" -ErrorAction Stop
        $maker = [string]$bios.SystemManufacturer
        if (-not $maker) { $maker = [string]$bios.SystemProductName }
        $Global:HwLenovoCache = ($maker -match "LENOVO|联想")
    } catch { }
    return $Global:HwLenovoCache
}

function Test-HwIntelGpu {
    if ($Global:HwIntelGpuCache -is [bool]) { return $Global:HwIntelGpuCache }
    # Get-GpuList 返回的是显卡名（DriverDesc）字符串数组，含 "Intel" 即有核显/Intel 独显
    $Global:HwIntelGpuCache = [bool](@(Get-GpuList) | Where-Object { $_ -match "Intel" })
    return $Global:HwIntelGpuCache
}

function Get-HardwareProfile {
    return [PSCustomObject]@{ Lenovo = (Test-HwLenovo); IntelGpu = (Test-HwIntelGpu) }
}
