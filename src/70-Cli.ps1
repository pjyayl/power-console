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
    return (Get-ItemProperty -LiteralPath $path).ACSettingIndex, (Get-ItemProperty -LiteralPath $path).DCSettingIndex
}

function Invoke-Cli {
    param([string]$Mode, [switch]$Status, [switch]$Verify, [switch]$Quiet)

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
        Write-Cli ("PowerConsole " + $Global:APP_VERSION + "   " + $(if ($Global:IsAdmin) { "管理员" } else { "标准用户" }) + " · " + $(if ($Global:HasBattery) { "笔记本" } else { "台式机" })) "DarkGray"
        Write-Cli ("当前方案 : " + $info.Name) "Cyan"
        Write-Cli ("方案 GUID: " + $info.Guid)
        Write-Cli ("对应模式 : " + (Get-ModeLabel (Get-ModeFromGuid $info.Guid)))
        foreach ($k in $Global:ModeCfg.Keys) {
            $ck = $Global:ModeCfg[$k].configKey
            $g = $Global:Config.$ck
            $state = if (-not $g) { "未创建" } elseif ((Get-SchemeGuids) -contains $g) { "已创建" } else { "已丢失(将自动重建)" }
            Write-Cli ("  " + $Global:ModeCfg[$k].label.PadRight(10) + " " + $state + "  " + $g)
        }
        return
    }

    if ($Verify) {
        $pass = 0; $fail = 0; $skip = 0
        Write-Cli ""
        Write-Cli ("自检：按 config/modes.json 逐项核对注册表实际值") "Cyan"
        foreach ($id in $Global:ModeCfg.Keys) {
            $m = $Global:ModeCfg[$id]
            $g = $Global:Config.($m.configKey)
            if (-not $g -or -not ((Get-SchemeGuids) -contains $g)) {
                Write-Cli ("[" + $m.label + "] 方案尚未创建，跳过") "DarkYellow"
                continue
            }
            Write-Cli ("== " + $m.label + " ==") "Cyan"
            foreach ($side in @("ac", "dc")) {
                $vals = $m.$side
                if (-not $vals) { continue }
                if ($side -eq "dc" -and $m.dcRequiresBattery -and -not $Global:HasBattery) { continue }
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
        }
        $color = if ($fail -eq 0) { "Green" } else { "Red" }
        Write-Cli ("合计 通过=" + $pass + "  不符=" + $fail) $color
        if ($fail -gt 0) { exit 1 }
        return
    }

    if ($NoGui) { return }
}
