# ============================================================
#  模式应用器：完全由 config\modes.json 驱动
#  旧版为游戏/AI/省电各写一个函数，参数散落在 300 行代码里；
#  现在只要改 JSON，代码不再关心具体数值。
# ============================================================

# ---------------------------------------------------------------
# 三档共用的"安全基线"
# 三个自定义方案是从内置方案复制来的，而 duplicatescheme 只复制"与默认不同"的项，
# 于是 合盖/电源键/关键电量 这些键在副本里往往根本不存在，缺键时就由 Windows 默认值兜底，
# 行为不可预期。所以每次切换都显式写一遍，让行为确定可查。
# ---------------------------------------------------------------
# 安全基线的数值表：应用与 -Verify 共用一份，避免"写的是一套、查的是另一套"
function Get-ModeSafetyPairs {
    return @(
        @{ Sub = $GUID_SUB_BUTTONS; Set = $GUID_SET_LIDACTION;    Ac = "0"; Dc = "1"; Label = "合盖(插电不动作/电池睡眠)" }
        @{ Sub = $GUID_SUB_BUTTONS; Set = $GUID_SET_PBUTTON;      Ac = "1"; Dc = "1"; Label = "电源键-睡眠" }
        @{ Sub = $GUID_SUB_BUTTONS; Set = $GUID_SET_SBUTTON;      Ac = "1"; Dc = "1"; Label = "睡眠键-睡眠" }
        @{ Sub = $GUID_SUB_BATTERY; Set = $GUID_SET_BATCRITLEVEL; Ac = "2"; Dc = "2"; Label = "关键电量 2%" }
        @{ Sub = $GUID_SUB_BATTERY; Set = $GUID_SET_BATCRITACTION; Ac = "2"; Dc = "2"; Label = "关键电量-休眠" }
    )
}

function Set-ModeSafety {
    param([string]$gd)
    foreach ($it in (Get-ModeSafetyPairs)) {
        Invoke-PowerCfgSetting -SchemeGuid $gd -SubGuid $it.Sub -SetGuid $it.Set -AcValue $it.Ac -DcValue $it.Dc -Desc $it.Label | Out-Null
    }
}

# 把一个模式的全部参数写进方案，最后激活
function Apply-ModeFromConfig {
    param([string]$Id)
    $m = $Global:ModeCfg[$Id]
    # 早退也必须记账：旧版直接 return 1 而 Apply-Mode 又丢弃返回值，
    # 结果是"方案没建出来"照样报成功并写 LastMode。
    if (-not $m) { $script:FailCount++; Write-Log ("未找到模式配置: " + $Id); return 1 }
    $gd = Get-WorkScheme $Id
    if (-not $gd) { $script:FailCount++; return 1 }
    Set-ModeSafety -gd $gd

    foreach ($side in @("ac", "dc")) {
        $vals = $m.$side
        if (-not $vals) { continue }
        if ($side -eq "dc" -and $m.dcRequiresBattery -and -not (Test-HasBattery)) {
            Write-Log "未检测到电池，跳过电池专属设置(DC)"
            continue
        }
        foreach ($prop in $vals.PSObject.Properties) {
            $key = $prop.Name
            $map = $PWR_MAP[$key]
            if (-not $map) { Write-Log ("modes.json 里有未知配置项: " + $key + "（已跳过）"); continue }
            $acV = if ($side -eq "ac") { [string]$prop.Value } else { $null }
            $dcV = if ($side -eq "dc") { [string]$prop.Value } else { $null }
            Invoke-PowerCfgSetting -SchemeGuid $gd -SubGuid $map[0] -SetGuid $map[1] -AcValue $acV -DcValue $dcV -Desc ($key) | Out-Null
        }
    }

    # OEM 专属项：只在对应硬件的机器上写（按 requires 逐项探测，一项不满足只跳该项，不连带探另一项）
    if ($m.oem) {
        foreach ($prop in $m.oem.PSObject.Properties) {
            $o = $prop.Value
            $need = [string]$o.requires
            if ($need -eq "lenovo" -and -not (Test-HwLenovo)) { Write-Log ("跳过 OEM 项 " + $prop.Name + "：本机不是联想设备"); continue }
            if ($need -eq "intel-gpu" -and -not (Test-HwIntelGpu)) { Write-Log ("跳过 OEM 项 " + $prop.Name + "：本机无 Intel 显卡"); continue }
            $map = $PWR_MAP[$prop.Name]
            if (-not $map) { Write-Log ("modes.json 里有未知 OEM 项: " + $prop.Name); continue }
            $acV = if ($null -ne $o.ac) { [string]$o.ac } else { $null }
            $dcV = if ($null -ne $o.dc) { [string]$o.dc } else { $null }
            Invoke-PowerCfgSetting -SchemeGuid $gd -SubGuid $map[0] -SetGuid $map[1] -AcValue $acV -DcValue $dcV -Desc ($prop.Name) | Out-Null
        }
    }

    Invoke-PowerCfg @("/setactive", $gd) ("激活 " + $Id) | Out-Null
    Write-Log ("已切换到[" + (Get-ModeLabel $Id) + "]")
    return 0
}

function Apply-BalancedMode {
    Invoke-PowerCfg @("/setactive", $GUID_BALANCED) "恢复平衡方案" | Out-Null
    Write-Log "已恢复到[平衡模式]"
}

# 执行一个模式，记录状态，返回失败条数
function Apply-Mode {
    param([string]$Mode)
    $script:FailCount = 0
    if ($Mode -eq "balanced") { Apply-BalancedMode }
    else {
        $rc = Apply-ModeFromConfig $Mode
        # 早退返回非 0 而 FailCount 没涨时补记一次，保证"失败条数"与"是否成功"一致
        if ($rc -ne 0 -and $script:FailCount -eq 0) { $script:FailCount = 1 }
    }
    if ($script:FailCount -gt 0) {
        # 失败不写 LastMode/ModeTime：否则重启后界面会把没生效的模式显示成当前模式
        Write-Log ("切换到[" + (Get-ModeLabel $Mode) + "]失败，" + $script:FailCount + " 项未生效（未记录为当前模式）")
    } else {
        $Global:Config.LastMode = $Mode
        $Global:Config.ModeTime = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
        Save-Config $Global:Config
    }
    return $script:FailCount
}

# 由当前激活方案反推模式（重启后仍能正确高亮）
function Get-ModeFromGuid {
    param([string]$Guid)
    if (-not $Guid) { return $Global:Config.LastMode }
    foreach ($k in $Global:ModeCfg.Keys) {
        $ck = $Global:ModeCfg[$k].configKey
        if ($ck -and $Guid -eq $Global:Config.$ck) { return $k }
    }
    if ($Guid -eq $GUID_BALANCED) { return "balanced" }
    return "other"
}

# 模式的中文标签来自 modes.json，改配置即可换名字
function Get-ModeLabel {
    param([string]$Mode)
    if ($Mode -eq "balanced") { return "平衡模式" }
    $m = $Global:ModeCfg[$Mode]
    if ($m -and $m.label) { return $m.label }
    return "其他方案"
}
