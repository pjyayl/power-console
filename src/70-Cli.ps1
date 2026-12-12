# ============================================================
#  命令行入口：不弹窗也能切模式 / 查状态 / 自检
#  这是给快捷键、计划任务、其他脚本用的，界面版走 Show-Main
# ============================================================

function Write-Cli {
    param([string]$Text, [string]$Color = "Gray")
    if ($Quiet) { return }
    Write-Host $Text -ForegroundColor $Color
}

# 读某个方案下某项的实际值（不存在返回 $null）
function Get-SettingValue {
    param([string]$SchemeGuid, [string]$SubGuid, [string]$SetGuid)
    $path = "HKLM:\SYSTEM\CurrentControlSet\Control\Power\User\PowerSchemes\$SchemeGuid\$SubGuid\$SetGuid"
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    # 一次 Get-ItemProperty 取两列：旧版连调两次，77 项校验的注册表读取直接翻倍
    $props = Get-ItemProperty -LiteralPath $path
    return $props.ACSettingIndex, $props.DCSettingIndex
}

function Invoke-Cli {
    param([string]$Mode, [switch]$Status, [switch]$Verify, [switch]$Quiet,
          [switch]$ProcList, [switch]$ProcApply, [switch]$AutoStatus)

    if ($AutoStatus) {
        $r = Load-AutoRules
        $running = Test-AutoDaemonRunning
        $st = Get-AutoState
        Write-Cli ""
        Write-Cli "自动切换" "Cyan"
        Write-Cli ("  总开关   : " + $(if ($r.enabled) { "启用" } else { "关闭" }))
        Write-Cli ("  插电 →   : " + (Get-ModeLabel ([string]$r.powerLine.ac)))
        Write-Cli ("  电池 →   : " + (Get-ModeLabel ([string]$r.powerLine.dc)))
        $idleMin = [int]$r.idle.minutes
        if ($idleMin -gt 0) { Write-Cli ("  空闲 " + $idleMin + " 分钟 → : " + (Get-ModeLabel ([string]$r.idle.mode))) }
        else { Write-Cli "  空闲切换 : 关" }
        Write-Cli ("  程序规则 : " + @($r.processes).Count + " 条")
        foreach ($p in @($r.processes)) { Write-Cli ("    " + ([string]$p.exe).PadRight(28) + " → " + (Get-ModeLabel ([string]$p.mode))) }
        Write-Cli ("  后台守护 : " + $(if ($running) { "运行中" } else { "未运行（PowerConsole.ps1 -AutoDaemon 或界面里启动）" }))
        if ($st -and $st.at) { Write-Cli ("  最近判定 : " + $st.at + "  " + $st.lastReason + " → " + $st.lastMode) }
    }


    if ($ProcList) {
        $rules = Load-ProcessRules
        $topo = Get-CpuTopology
        Write-Cli ""
        Write-Cli ("进程规则（本机 " + $topo.Logical + " 个逻辑处理器）: " + @($rules.items).Count + " 条") "Cyan"
        if (@($rules.items).Count -eq 0) { Write-Cli "  还没有保存任何规则，在图形界面 → 进程管理 里添加" "DarkGray" }
        $procTable = New-ProcessTable   # 一次枚举全进程多条规则共用（旧版每条规则重扫一遍）
        foreach ($it in @($rules.items)) {
            $mask = [uint64]0
            if ($it.cores -and @($it.cores).Count -gt 0) { $mask = ConvertTo-CoreMask -Cores @($it.cores) }
            $coreText = if ($mask -ne 0) { Format-CoreList -Mask $mask } else { "-" }
            $pLabel = if ($it.priority) { (Get-PriorityLevel -Key $it.priority).Label } else { "-" }
            Write-Cli ("  " + ([string]$it.exe).PadRight(28) + "优先级=" + $pLabel.PadRight(6) + " 核心=" + $coreText.PadRight(18) + " " + (Get-ProcessRuleStatus -Rule $it -Table $procTable))
        }
    }

    if ($ProcApply) {
        $r = Apply-AllProcessRules
        if ($r.Rules -eq 0) { Write-Cli "没有可应用的进程规则" "DarkYellow" }
        elseif ($r.Fail -gt 0) { Write-Cli ("已应用 " + $r.Ok + " 个实例，失败 " + $r.Fail + " 个（提权进程需管理员）") "Yellow" }
        else { Write-Cli ("已按 " + $r.Rules + " 条规则应用 " + $r.Ok + " 个实例") "Green" }
    }

    if ($ProcList -or $ProcApply -or $AutoStatus) { return }

    if ($Mode) {
        $fail = Apply-Mode $Mode
        $label = Get-ModeLabel $Mode
        if ($fail -gt 0) { Write-Cli ("已尝试切换到[" + $label + "]，但有 " + $fail + " 项写入失败，详见 logs/console.log") "Yellow" }
        else { Write-Cli ("已切换到[" + $label + "]") "Green" }
        if (-not $Status -and -not $Verify) { return }
    }

    if ($Status) {
        $info = Get-ActiveSchemeInfo
        Write-Cli ""
        Write-Cli ("PowerConsole " + $Global:APP_VERSION + "   " + $(if ($Global:IsAdmin) { "管理员" } else { "标准用户" }) + " · " + $(if (Test-HasBattery) { "笔记本" } else { "台式机" })) "DarkGray"
        Write-Cli ("当前方案 : " + $info.Name) "Cyan"
        Write-Cli ("方案 GUID: " + $info.Guid)
        Write-Cli ("对应模式 : " + (Get-ModeLabel (Get-ModeFromGuid $info.Guid)))
        $schemeGuids = Get-SchemeGuids
        foreach ($k in $Global:ModeCfg.Keys) {
            $ck = $Global:ModeCfg[$k].configKey
            $g = $Global:Config.$ck
            $state = if (-not $g) { "未创建" } elseif ($schemeGuids -contains $g) { "已创建" } else { "已丢失(将自动重建)" }
            Write-Cli ("  " + $Global:ModeCfg[$k].label.PadRight(10) + " " + $state + "  " + $g)
        }
        return
    }

    if ($Verify) {
        $pass = 0; $fail = 0
        Write-Cli ""
        Write-Cli ("自检：按 config/modes.json 逐项核对注册表实际值") "Cyan"
        $schemes = @(Get-SchemeGuids)
        foreach ($id in $Global:ModeCfg.Keys) {
            $m = $Global:ModeCfg[$id]
            $g = $Global:Config.($m.configKey)
            if (-not $g -or -not ($schemes -contains $g)) {
                Write-Cli ("[" + $m.label + "] 方案尚未创建，跳过") "DarkYellow"
                continue
            }
            Write-Cli ("== " + $m.label + " ==") "Cyan"

            # 1) 安全基线：每次切换都会写，必须一起核对（旧版漏查，改了也发现不了）
            foreach ($it in (Get-ModeSafetyPairs)) {
                $pair = Get-SettingValue -SchemeGuid $g -SubGuid $it.Sub -SetGuid $it.Set
                if ("$($pair[0])" -eq $it.Ac) { $pass++ } else {
                    $fail++
                    Write-Cli ("  FAIL " + $it.Label.PadRight(20) + "AC 实际=" + $pair[0] + " 期望=" + $it.Ac) "Red"
                }
                if ("$($pair[1])" -eq $it.Dc) { $pass++ } else {
                    $fail++
                    Write-Cli ("  FAIL " + $it.Label.PadRight(20) + "DC 实际=" + $pair[1] + " 期望=" + $it.Dc) "Red"
                }
            }

            # 2) modes.json 的 ac / dc 项
            foreach ($side in @("ac", "dc")) {
                $vals = $m.$side
                if (-not $vals) { continue }
                if ($side -eq "dc" -and $m.dcRequiresBattery -and -not (Test-HasBattery)) { continue }
                foreach ($prop in $vals.PSObject.Properties) {
                    $map = $PWR_MAP[$prop.Name]
                    if (-not $map) { continue }
                    $pair = Get-SettingValue -SchemeGuid $g -SubGuid $map[0] -SetGuid $map[1]
                    $real = if ($side -eq "ac") { $pair[0] } else { $pair[1] }
                    if ("$real" -eq [string]$prop.Value) { $pass++ }
                    else {
                        $fail++
                        Write-Cli ("  FAIL " + $prop.Name.PadRight(20) + $side.ToUpper() + " 实际=" + $real + " 期望=" + $prop.Value) "Red"
                    }
                }
            }

            # 3) OEM 项：只在本机硬件满足 requires 时才写，故也只在满足时核对（按项拆分探测，各走各的缓存）
            if ($m.oem) {
                foreach ($prop in $m.oem.PSObject.Properties) {
                    $o = $prop.Value
                    $need = [string]$o.requires
                    if ($need -eq "lenovo" -and -not (Test-HwLenovo)) { continue }
                    if ($need -eq "intel-gpu" -and -not (Test-HwIntelGpu)) { continue }
                    $map = $PWR_MAP[$prop.Name]
                    if (-not $map) { continue }
                    $pair = Get-SettingValue -SchemeGuid $g -SubGuid $map[0] -SetGuid $map[1]
                    foreach ($side in @("ac", "dc")) {
                        if ($null -eq $o.$side) { continue }
                        $real = if ($side -eq "ac") { $pair[0] } else { $pair[1] }
                        if ("$real" -eq [string]$o.$side) { $pass++ }
                        else {
                            $fail++
                            Write-Cli ("  FAIL " + $prop.Name.PadRight(20) + $side.ToUpper() + " 实际=" + $real + " 期望=" + $o.$side) "Red"
                        }
                    }
                }
            }
        }
        $color = if ($fail -eq 0) { "Green" } else { "Red" }
        Write-Cli ("合计 通过=" + $pass + "  不符=" + $fail) $color
        if ($fail -gt 0) { exit 1 }
        if ($pass -eq 0) {
            # 旧版在这里 return，exit=0，CI 永远绿。零校验项必须明确失败。
            Write-Cli "没有任何可校验的项：电源方案尚未创建。先运行 -Mode game 创建方案，再执行 -Verify。" "Red"
            exit 2
        }
        return
    }

    if ($NoGui) { return }
}
