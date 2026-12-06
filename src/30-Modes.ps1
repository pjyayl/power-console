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
function Set-ModeSafety {
    param([string]$gd)
    $pairs = @(
        @($GUID_SUB_BUTTONS, $GUID_SET_LIDACTION,     "0", "1", "合盖(插电不动作/电池睡眠)"),
        @($GUID_SUB_BUTTONS, $GUID_SET_PBUTTON,       "1", "1", "电源键-睡眠"),
        @($GUID_SUB_BUTTONS, $GUID_SET_SBUTTON,       "1", "1", "睡眠键-睡眠"),
        @($GUID_SUB_BATTERY, $GUID_SET_BATCRITLEVEL,  "2", "2", "关键电量 2%"),
        @($GUID_SUB_BATTERY, $GUID_SET_BATCRITACTION, "2", "2", "关键电量-休眠")
    )
    foreach ($it in $pairs) {
        Invoke-PowerCfg @("/setacvalueindex", $gd, $it[0], $it[1], $it[2]) ("AC " + $it[4]) | Out-Null
        Invoke-PowerCfg @("/setdcvalueindex", $gd, $it[0], $it[1], $it[3]) ("DC " + $it[4]) | Out-Null
    }
}

# 把一个模式的全部参数写进方案，最后激活
function Apply-ModeFromConfig {
    param([string]$Id)
    $m = $Global:ModeCfg[$Id]
    if (-not $m) { Write-Log ("未找到模式配置: " + $Id); return 1 }
    $gd = Get-WorkScheme $Id
    if (-not $gd) { return 1 }
    Set-ModeSafety -gd $gd

    foreach ($side in @("ac", "dc")) {
        $vals = $m.$side
        if (-not $vals) { continue }
        if ($side -eq "dc" -and $m.dcRequiresBattery -and -not $Global:HasBattery) {
            Write-Log "未检测到电池，跳过电池专属设置(DC)"
            continue
        }
        $verb = if ($side -eq "ac") { "/setacvalueindex" } else { "/setdcvalueindex" }
        foreach ($prop in $vals.PSObject.Properties) {
            $key = $prop.Name
            $map = $PWR_MAP[$key]
            if (-not $map) { Write-Log ("modes.json 里有未知配置项: " + $key + "（已跳过）"); continue }
            Invoke-PowerCfg @($verb, $gd, $map[0], $map[1], [string]$prop.Value) (($side.ToUpper()) + " " + $key) | Out-Null
        }
    }

    # OEM 专属项：只在对应硬件的机器上写
    if ($m.oem) {
        $hw = $Global:HwProfile
        foreach ($prop in $m.oem.PSObject.Properties) {
            $o = $prop.Value
            $need = [string]$o.requires
            if ($need -eq "lenovo" -and -not $hw.Lenovo) { Write-Log ("跳过 OEM 项 " + $prop.Name + "：本机不是联想设备"); continue }
            if ($need -eq "intel-gpu" -and -not $hw.IntelGpu) { Write-Log ("跳过 OEM 项 " + $prop.Name + "：本机无 Intel 显卡"); continue }
            $map = $PWR_MAP[$prop.Name]
            if (-not $map) { Write-Log ("modes.json 里有未知 OEM 项: " + $prop.Name); continue }
            if ($null -ne $o.ac) { Invoke-PowerCfg @("/setacvalueindex", $gd, $map[0], $map[1], [string]$o.ac) ("AC " + $prop.Name) | Out-Null }
            if ($null -ne $o.dc) { Invoke-PowerCfg @("/setdcvalueindex", $gd, $map[0], $map[1], [string]$o.dc) ("DC " + $prop.Name) | Out-Null }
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
    else { [void](Apply-ModeFromConfig $Mode) }
    $Global:Config.LastMode = $Mode
    $Global:Config.ModeTime = (Get-Date -Format "yyyy-MM-dd HH:mm:ss")
    Save-Config $Global:Config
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

function Detect-ModeFromSystem {
    return Get-ModeFromGuid (Get-ActiveSchemeGuid)
}

# 模式的中文标签来自 modes.json，改配置即可换名字
function Get-ModeLabel {
    param([string]$Mode)
    if ($Mode -eq "balanced") { return "平衡模式" }
    $m = $Global:ModeCfg[$Mode]
    if ($m -and $m.label) { return $m.label }
    return "其他方案"
}
