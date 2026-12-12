# ============================================================
#  45-Process —— 进程优先级与核心分配
#
#  与「电源方案」互不影响：电源方案管的是整套系统的功耗策略，
#  这里管的是「某个程序拿多少 CPU 资源」，两者可以叠加。
#
#  规则存在 config\process-rules.json，按 exe 文件名匹配（升级换路径也认）。
#  第一次改动某个程序前，把它的原优先级/亲和性存进 config\process-backup.json，
#  供「一键还原」使用；已存在备份时绝不覆盖（否则还原后回不到最初状态）。
# ============================================================

$PROC_RULES_PATH  = Join-Path $CONFIG_DIR "process-rules.json"
$PROC_BACKUP_PATH = Join-Path $CONFIG_DIR "process-backup.json"

# 系统关键进程：改它们的优先级或亲和性轻则卡死、重则蓝屏/登录失败，直接不给设
$PROC_EXCLUDE = @(
    "System", "Idle", "Registry", "Memory Compression", "Secure System",
    "csrss", "wininit", "winlogon", "services", "lsass", "smss", "svchost",
    "dwm", "fontdrvhost", "audiodg", "WUDFHost", "ctfmon", "sihost",
    "taskhostw", "ShellExperienceHost", "StartMenuExperienceHost",
    "SecurityHealthService", "SecurityHealthSystray", "MsMpEng", "NisSrv",
    "LogonUI", "WerFaultSecure", "TrustedInstaller", "WmiPrvSE", "spoolsv"
)

if (-not ("ProcNative" -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class ProcNative {
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern IntPtr OpenProcess(uint access, bool inherit, int pid);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetPriorityClass(IntPtr h, uint cls);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern uint GetPriorityClass(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool SetProcessAffinityMask(IntPtr h, UIntPtr mask);
    [DllImport("kernel32.dll", SetLastError = true)]
    public static extern bool GetProcessAffinityMask(IntPtr h, out UIntPtr procMask, out UIntPtr sysMask);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetLogicalProcessorInformationEx(int rel, IntPtr buf, ref int len);

    // PROCESS_QUERY_INFORMATION | PROCESS_SET_INFORMATION
    public const uint QUERY_SET = 0x0400u | 0x0200u;

    // 每个逻辑处理器的 EfficiencyClass：0 = 性能核，值越大越偏能效核。
    // 返回 -1 表示该位没有逻辑处理器（SMT 兄弟核）。非混合架构 CPU 全为 0。
    public static int[] GetCoreEfficiency() {
        int len = 0;
        GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref len);
        if (len <= 0) return new int[0];
        IntPtr buf = Marshal.AllocHGlobal(len);
        try {
            if (!GetLogicalProcessorInformationEx(0, buf, ref len)) return new int[0];
            Dictionary<int, int> map = new Dictionary<int, int>();
            int off = 0;
            while (off < len) {
                // SYSTEM_LOGICAL_PROCESSOR_INFORMATION_EX: Relationship(DWORD) + Size(DWORD) + union
                int rel = Marshal.ReadInt32(buf, off);
                int size = Marshal.ReadInt32(buf, off + 4);
                if (size <= 0) break;
                if (rel == 0) {
                    // union 从 off+8 开始：Flags(1) + EfficiencyClass(1) + Reserved(20) + GroupCount(2) + GroupMask[]
                    int eff = Marshal.ReadByte(buf, off + 9);
                    int groupCount = Marshal.ReadInt16(buf, off + 30);
                    for (int g = 0; g < groupCount; g++) {
                        int gOff = off + 32 + g * 16;   // GROUP_AFFINITY: Mask(8) + Group(2) + pad
                        ulong mask = (ulong)Marshal.ReadInt64(buf, gOff);
                        int group = Marshal.ReadInt16(buf, gOff + 8);
                        for (int b = 0; b < 64; b++) {
                            if ((mask & (1UL << b)) != 0) map[group * 64 + b] = eff;
                        }
                    }
                }
                off += size;
            }
            if (map.Count == 0) return new int[0];
            int max = 0;
            foreach (int k in map.Keys) { if (k > max) max = k; }
            int[] res = new int[max + 1];
            for (int i = 0; i < res.Length; i++) res[i] = -1;
            foreach (KeyValuePair<int, int> kv in map) res[kv.Key] = kv.Value;
            return res;
        } finally { Marshal.FreeHGlobal(buf); }
    }
}
"@ -ErrorAction SilentlyContinue
}

# ============================================================
#  优先级
# ============================================================
$Global:PRIO_LEVELS = @(
    @{ Key = "Idle";        Value = 0x40;   Label = "低";       Short = "低";     Hint = "只在 CPU 空闲时运行" }
    @{ Key = "BelowNormal"; Value = 0x4000; Label = "低于正常"; Short = "较低";   Hint = "后台下载/同步/转码" }
    @{ Key = "Normal";      Value = 0x20;   Label = "正常";     Short = "正常";   Hint = "系统默认" }
    @{ Key = "AboveNormal"; Value = 0x8000; Label = "高于正常"; Short = "较高";   Hint = "轻度优先" }
    @{ Key = "High";        Value = 0x80;   Label = "高";       Short = "高";     Hint = "游戏/前台主力程序" }
    @{ Key = "RealTime";    Value = 0x100;  Label = "实时（不推荐）"; Short = "实时"; Hint = "会饿死系统进程，仅特殊用途" }
)

function Get-PriorityLevel {
    param([string]$Key)
    foreach ($lv in $Global:PRIO_LEVELS) { if ($lv.Key -eq $Key) { return $lv } }
    return $Global:PRIO_LEVELS[2]
}

function Get-PriorityKeyFromValue {
    param([uint32]$Value)
    # GetPriorityClass() 读取失败时返回 0；旧版把它映射成 "Normal"，
    # 界面上于是把"读不到"显示成"正常"，掩盖了权限不足之类的问题。
    if ($Value -eq 0) { return "" }
    foreach ($lv in $Global:PRIO_LEVELS) { if ($lv.Value -eq $Value) { return $lv.Key } }
    return ""
}

# ============================================================
#  CPU 拓扑与核心预设
# ============================================================
function Get-CpuTopology {
    if ($Global:TopoCache) { return $Global:TopoCache }   # hashtable 恒为真值，$false 哨兵不适用，直接判存在即可
    $logical = [Environment]::ProcessorCount
    $eff = @()
    try { $eff = @([ProcNative]::GetCoreEfficiency()) } catch { $eff = @() }

    $classes = @{}
    $all = [uint64]0
    for ($i = 0; $i -lt $eff.Count; $i++) {
        if ($eff[$i] -lt 0) { continue }
        if ($i -ge 64) { break }
        $all = $all -bor ([uint64]1 -shl $i)
        $k = [string]$eff[$i]
        if (-not $classes.ContainsKey($k)) { $classes[$k] = [uint64]0 }
        $classes[$k] = $classes[$k] -bor ([uint64]1 -shl $i)
    }
    if ($all -eq 0) { $all = [uint64](([math]::Pow(2, [Math]::Min($logical, 64))) - 1) }

    $sysMask = $all
    try {
        $h = [ProcNative]::OpenProcess([ProcNative]::QUERY_SET, $false, $PID)
        if ($h -ne [IntPtr]::Zero) {
            $pm = [UIntPtr]::Zero; $sm = [UIntPtr]::Zero
            if ([ProcNative]::GetProcessAffinityMask($h, [ref]$pm, [ref]$sm)) {
                if ($sm.ToUInt64() -ne 0) { $sysMask = $sm.ToUInt64() }
            }
            [void][ProcNative]::CloseHandle($h)
        }
    } catch { }

    $list = @()
    foreach ($k in ($classes.Keys | Sort-Object { [int]$_ })) {
        $list += @{ Class = [int]$k; Mask = $classes[$k]; Count = (Get-MaskCoreList -Mask $classes[$k]).Count }
    }

    $maskAll = [uint64]($all -band $sysMask)
    $topo = @{
        Logical   = $logical
        AllMask   = $maskAll
        SysMask   = [uint64]$sysMask
        # 亲和性掩码按组 64 位：>64 逻辑核的机器只能用第 0 组。
        # 界面文案必须按"真实可用的核数"说话，不能拿 Logical 冒充，否则显示与行为不符。
        CoreCount = @(Get-MaskCoreList -Mask $maskAll).Count
        Classes   = $list
        HasHybrid = ($list.Count -gt 1)
        Groups    = [int][Math]::Ceiling($logical / 64.0)
    }
    $Global:TopoCache = $topo
    return $topo
}

function Get-MaskCoreList {
    param([uint64]$Mask)
    $cores = @()
    for ($i = 0; $i -lt 64; $i++) {
        if (($Mask -band ([uint64]1 -shl $i)) -ne 0) { $cores += $i }
    }
    return $cores
}

function ConvertTo-CoreMask {
    param([int[]]$Cores)
    $m = [uint64]0
    foreach ($c in $Cores) {
        if ($c -ge 0 -and $c -lt 64) { $m = $m -bor ([uint64]1 -shl $c) }
    }
    return $m
}

# "0-3,8,10-11" → @(0,1,2,3,8,10,11)；无法识别的片段忽略
function ConvertFrom-CoreString {
    param([string]$Text)
    $cores = @()
    if (-not $Text) { return $cores }
    foreach ($part in ($Text -split '[,\s;]+')) {
        if (-not $part) { continue }
        if ($part -match '^(\d+)\s*[-~]\s*(\d+)$') {
            $a = [int]$Matches[1]; $b = [int]$Matches[2]
            if ($a -gt $b) { $t = $a; $a = $b; $b = $t }
            for ($i = $a; $i -le $b -and $i -lt 64; $i++) { $cores += $i }
        } elseif ($part -match '^\d+$') {
            $n = [int]$part
            if ($n -lt 64) { $cores += $n }
        }
    }
    return @($cores | Sort-Object -Unique)
}

# "0-5,8,10-11" 形式，用于界面显示
function Format-CoreList {
    param([uint64]$Mask)
    $cores = @(Get-MaskCoreList -Mask $Mask)
    if ($cores.Count -eq 0) { return "无" }
    $parts = @()
    $start = $cores[0]; $prev = $cores[0]
    for ($i = 1; $i -lt $cores.Count; $i++) {
        if ($cores[$i] -eq $prev + 1) { $prev = $cores[$i]; continue }
        if ($start -eq $prev) { $parts += "$start" } else { $parts += "$start-$prev" }
        $start = $cores[$i]; $prev = $cores[$i]
    }
    if ($start -eq $prev) { $parts += "$start" } else { $parts += "$start-$prev" }
    return ($parts -join ",")
}

# 核心预设：全部 / 性能核 / 能效核 / 低功耗核（按 EfficiencyClass 自动生成）
function Get-CorePresets {
    $topo = Get-CpuTopology
    $presets = @()
    $presets += @{ Key = "all"; Label = ("全部 " + $topo.CoreCount + " 核"); Mask = $topo.AllMask }
    if ($topo.HasHybrid) {
        $names = @("性能核", "能效核", "低功耗核", "第四类核")
        $idx = 0
        foreach ($c in $topo.Classes) {
            $nm = if ($idx -lt $names.Count) { $names[$idx] } else { "第" + ($idx + 1) + "类核" }
            $presets += @{ Key = ("c" + $c.Class); Label = ($nm + " " + $c.Count + " 核"); Mask = $c.Mask }
            $idx++
        }
    }
    return $presets
}

# 把掩码翻成"全部/性能核 6 核/自定义"这类可读文字
function Get-MaskLabel {
    param([uint64]$Mask)
    $topo = Get-CpuTopology
    if ($Mask -eq 0) { return "不改" }
    if ($Mask -eq $topo.AllMask) { return ("全部 " + $topo.CoreCount + " 核") }
    foreach ($p in (Get-CorePresets)) {
        if ($p.Mask -eq $Mask) { return $p.Label }
    }
    $n = @(Get-MaskCoreList -Mask $Mask).Count
    return ("自定义 " + $n + " 核 (" + (Format-CoreList -Mask $Mask) + ")")
}

# ============================================================
#  进程读写（返回 0 = 成功，非 0 = Win32 错误码）
# ============================================================
function Set-ProcessPriorityNative {
    param([int]$ProcessId, [string]$PriorityKey)
    $lv = Get-PriorityLevel -Key $PriorityKey
    $h = [ProcNative]::OpenProcess([ProcNative]::QUERY_SET, $false, $ProcessId)
    if ($h -eq [IntPtr]::Zero) { return [System.Runtime.InteropServices.Marshal]::GetLastWin32Error() }
    try {
        if (-not [ProcNative]::SetPriorityClass($h, [uint32]$lv.Value)) {
            return [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
        }
        return 0
    } finally { [void][ProcNative]::CloseHandle($h) }
}

function Set-ProcessAffinityNative {
    param([int]$ProcessId, [uint64]$Mask)
    if ($Mask -eq 0) { return 87 }   # ERROR_INVALID_PARAMETER
    $h = [ProcNative]::OpenProcess([ProcNative]::QUERY_SET, $false, $ProcessId)
    if ($h -eq [IntPtr]::Zero) { return [System.Runtime.InteropServices.Marshal]::GetLastWin32Error() }
    try {
        if (-not [ProcNative]::SetProcessAffinityMask($h, [UIntPtr]::new($Mask))) {
            return [System.Runtime.InteropServices.Marshal]::GetLastWin32Error()
        }
        return 0
    } finally { [void][ProcNative]::CloseHandle($h) }
}

# 读某个进程当前的优先级与亲和性（失败返回 $null）
function Get-ProcessRuntimeState {
    param([int]$ProcessId)
    $h = [ProcNative]::OpenProcess([ProcNative]::QUERY_SET, $false, $ProcessId)
    if ($h -eq [IntPtr]::Zero) { return $null }
    try {
        $cls = [ProcNative]::GetPriorityClass($h)
        $pm = [UIntPtr]::Zero; $sm = [UIntPtr]::Zero
        $aff = [uint64]0
        if ([ProcNative]::GetProcessAffinityMask($h, [ref]$pm, [ref]$sm)) { $aff = $pm.ToUInt64() }
        return @{ PriorityKey = (Get-PriorityKeyFromValue -Value $cls); Affinity = $aff }
    } finally { [void][ProcNative]::CloseHandle($h) }
}

function Test-ProcExcluded {
    param([string]$ExeName)
    $name = [System.IO.Path]::GetFileNameWithoutExtension($ExeName)
    foreach ($e in $PROC_EXCLUDE) {
        if ($name -ieq $e) { return $true }
    }
    return $false
}

# 规则键归一化：配置文件里存的是 "game.exe"，Get-Process 给的是 "game"。
# 两侧必须用同一个键，否则运行中的程序永远匹配不到已保存的规则。
function Get-ProcessRuleKey {
    param([string]$Exe)
    if (-not $Exe) { return "" }
    return ([System.IO.Path]::GetFileNameWithoutExtension([string]$Exe)).ToLowerInvariant()
}

# ============================================================
#  规则文件
# ============================================================
function New-EmptyProcessRules {
    return [PSCustomObject]@{ version = 1; autoApply = $true; items = @() }
}

function Load-ProcessRules {
    if (-not (Test-Path -LiteralPath $PROC_RULES_PATH)) { return (New-EmptyProcessRules) }
    try {
        $txt = Read-TextFileSafe -Path $PROC_RULES_PATH
        if (-not $txt) { return (New-EmptyProcessRules) }
        $obj = $txt | ConvertFrom-Json
        if (-not $obj.items) { $obj | Add-Member -NotePropertyName items -NotePropertyValue @() -Force }
        return $obj
    } catch {
        Write-Log ("读取进程规则失败: " + $_.Exception.Message)
        return (New-EmptyProcessRules)
    }
}

function Save-ProcessRules {
    param($Rules)
    try {
        $json = $Rules | ConvertTo-Json -Depth 6
        Write-TextFileSafe -Path $PROC_RULES_PATH -Text ($json + "`r`n") | Out-Null
        return $true
    } catch {
        Write-Log ("保存进程规则失败: " + $_.Exception.Message)
        return $false
    }
}

function Get-ProcessRule {
    param([string]$Exe)
    $key = Get-ProcessRuleKey $Exe
    $rules = Load-ProcessRules
    foreach ($it in @($rules.items)) {
        if ((Get-ProcessRuleKey $it.exe) -eq $key) { return $it }
    }
    return $null
}

function Set-ProcessRule {
    param([string]$Exe, [string]$Priority, [int[]]$Cores, [string]$Label)
    if (-not $Exe) { return $false }
    $key = Get-ProcessRuleKey $Exe
    $rules = Load-ProcessRules
    $items = @()
    $found = $null
    foreach ($it in @($rules.items)) {
        if ((Get-ProcessRuleKey $it.exe) -eq $key) { $found = $it } else { $items += $it }
    }
    if (-not $found) { $found = [PSCustomObject]@{ exe = $Exe } }
    $found | Add-Member -NotePropertyName priority -NotePropertyValue $Priority -Force
    $coresArr = @()
    if ($Cores) { $coresArr = @($Cores | Sort-Object) }
    $found | Add-Member -NotePropertyName cores -NotePropertyValue $coresArr -Force
    if ($Label) { $found | Add-Member -NotePropertyName label -NotePropertyValue $Label -Force }
    $found | Add-Member -NotePropertyName added -NotePropertyValue ((Get-Date -Format "yyyy-MM-dd HH:mm")) -Force
    $items += $found
    $rules.items = $items
    return (Save-ProcessRules -Rules $rules)
}

function Remove-ProcessRule {
    param([string]$Exe)
    $key = Get-ProcessRuleKey $Exe
    $rules = Load-ProcessRules
    $items = @()
    foreach ($it in @($rules.items)) { if ((Get-ProcessRuleKey $it.exe) -ne $key) { $items += $it } }
    $rules.items = $items
    return (Save-ProcessRules -Rules $rules)
}

# 正在运行的实例（按 exe 名匹配，可能多个）
# $Table 可选：批量应用时由 New-ProcessTable 预先建好，避免每条规则都重扫一遍进程表
function Get-ProcessInstances {
    param([string]$Exe, $Table)
    $name = Get-ProcessRuleKey $Exe
    if ($null -ne $Table) {
        if ($Table.ContainsKey($name)) { return @($Table[$name]) }
        return @()
    }
    $out = @()
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        if ((Get-ProcessRuleKey $p.ProcessName) -eq $name) { $out += $p }
    }
    return $out
}

# 一次枚举全部进程，按 exe 名分组：N 条规则共用一份快照
function New-ProcessTable {
    $t = @{}
    foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
        $k = Get-ProcessRuleKey $p.ProcessName
        if (-not $t.ContainsKey($k)) { $t[$k] = @() }
        $t[$k] += $p
    }
    return $t
}

# ============================================================
#  备份与还原
# ============================================================
function Save-ProcessBackup {
    param($Entries)
    # 按 exe 逐条合并：README 承诺"每个程序第一次改前记录原值"，
    # 旧版整文件"有就跳过"导致第二个程序的原值永远记不下来、还原也没它。
    $obj = Get-ProcessBackupInfo
    if (-not $obj) {
        $obj = [PSCustomObject]@{ savedAt = (Get-Date -Format "yyyy-MM-dd HH:mm:ss"); items = @() }
    }
    $items = @($obj.items)
    $existing = @{}
    foreach ($it in $items) {
        if ($it -and $it.exe) { $existing[(Get-ProcessRuleKey $it.exe)] = $true }
    }
    $added = 0
    foreach ($e in @($Entries)) {
        if (-not $e -or -not $e.exe) { continue }
        $k = Get-ProcessRuleKey $e.exe
        if ($existing.ContainsKey($k)) { continue }   # 已有原值，绝不覆盖
        $items += $e
        $existing[$k] = $true
        $added++
    }
    if ($added -eq 0) { return }
    $obj | Add-Member -NotePropertyName items -NotePropertyValue $items -Force
    try {
        Write-TextFileSafe -Path $PROC_BACKUP_PATH -Text (($obj | ConvertTo-Json -Depth 5) + "`r`n") | Out-Null
    } catch { Write-Log ("保存进程备份失败: " + $_.Exception.Message) }
}

function Get-ProcessBackupInfo {
    if (-not (Test-Path -LiteralPath $PROC_BACKUP_PATH)) { return $null }
    try {
        $txt = Read-TextFileSafe -Path $PROC_BACKUP_PATH
        if (-not $txt) { return $null }
        return ($txt | ConvertFrom-Json)
    } catch { return $null }
}

function Restore-ProcessBackup {
    $bak = Get-ProcessBackupInfo
    if (-not $bak) { return 0 }
    $ok = 0
    $table = New-ProcessTable   # 一次枚举全部进程，多个备份条目共用
    foreach ($it in @($bak.items)) {
        foreach ($p in (Get-ProcessInstances -Exe $it.exe -Table $table)) {
            if ($it.priority) {
                $r1 = Set-ProcessPriorityNative -ProcessId $p.Id -PriorityKey $it.priority
                if ($r1 -eq 0) { $ok++ } else { Write-Log ("还原优先级失败 " + $it.exe + " (pid " + $p.Id + ") err=" + $r1) }
            }
            if ($it.affinity -and [uint64]$it.affinity -ne 0) {
                $r2 = Set-ProcessAffinityNative -ProcessId $p.Id -Mask ([uint64]$it.affinity)
                if ($r2 -ne 0) { Write-Log ("还原核心分配失败 " + $it.exe + " (pid " + $p.Id + ") err=" + $r2) }
            }
        }
    }
    Write-Log ("已按备份还原进程设置，生效 " + $ok + " 项")
    return $ok
}

function Clear-ProcessBackup {
    if (Test-Path -LiteralPath $PROC_BACKUP_PATH) {
        Remove-Item -LiteralPath $PROC_BACKUP_PATH -Force -ErrorAction SilentlyContinue
    }
}

# 移除某条规则时同步删掉备份里的对应条目——否则日后点"还原上次设置"会把已删规则的程序原值误恢复回去
function Remove-ProcessBackupEntry {
    param([string]$Exe)
    $bak = Get-ProcessBackupInfo
    if (-not $bak) { return $false }
    $key = Get-ProcessRuleKey $Exe
    $items = @()
    $hit = $false
    foreach ($it in @($bak.items)) {
        if ((Get-ProcessRuleKey $it.exe) -eq $key) { $hit = $true; continue }
        $items += $it
    }
    if (-not $hit) { return $false }
    $bak.items = $items
    try {
        Write-TextFileSafe -Path $PROC_BACKUP_PATH -Text (($bak | ConvertTo-Json -Depth 5) + "`r`n") | Out-Null
        return $true
    } catch {
        Write-Log ("移除进程备份条目失败: " + $_.Exception.Message)
        return $false
    }
}

# ============================================================
#  应用
# ============================================================
# 对某个规则立即生效：对每个正在运行的实例设优先级/亲和性
# 返回 @{ Ok; Fail; Running; Err }
function Apply-ProcessRule {
    param([string]$Exe, [switch]$SkipBackup, $Rule, $ProcTable)
    # $Rule / $ProcTable 可预置：批量应用时不必每条规则重读一次规则文件、重扫一次进程表
    # 注意：PowerShell 变量名大小写不敏感，参数 $Rule 与局部 $rule 是同一个变量，
    # 这里统一用 $ruleItem，避免"自己给自己赋值"的歧义。
    $ruleItem = if ($Rule) { $Rule } else { Get-ProcessRule -Exe $Exe }
    if (-not $ruleItem) { return @{ Ok = 0; Fail = 0; Running = 0; Err = "无规则" } }
    $inst = @(Get-ProcessInstances -Exe $Exe -Table $ProcTable)
    if ($inst.Count -eq 0) { return @{ Ok = 0; Fail = 0; Running = 0; Err = "" } }

    if (-not $SkipBackup) {
        $snap = @()
        foreach ($p in $inst) {
            $st = Get-ProcessRuntimeState -ProcessId $p.Id
            if ($st) {
                $snap += [PSCustomObject]@{ exe = $Exe; priority = $st.PriorityKey; affinity = $st.Affinity }
                break
            }
        }
        if ($snap.Count -gt 0) { Save-ProcessBackup -Entries $snap }
    }

    $ok = 0; $fail = 0; $lastErr = ""
    $cores = @()
    if ($ruleItem.cores) { $cores = @($ruleItem.cores) }
    $mask = if ($cores.Count -gt 0) { ConvertTo-CoreMask -Cores $cores } else { [uint64]0 }
    foreach ($p in $inst) {
        $good = $true
        if ($ruleItem.priority) {
            $r = Set-ProcessPriorityNative -ProcessId $p.Id -PriorityKey $ruleItem.priority
            if ($r -ne 0) {
                $good = $false; $lastErr = ("优先级 err=" + $r + "（提权进程需以管理员身份运行）")
            }
        }
        if ($mask -ne 0) {
            $r2 = Set-ProcessAffinityNative -ProcessId $p.Id -Mask $mask
            if ($r2 -ne 0) {
                $good = $false; $lastErr = ("核心分配 err=" + $r2)
            }
        }
        if ($good) { $ok++ } else { $fail++ }
    }
    if ($fail -gt 0) { Write-Log ("进程规则部分失败: " + $Exe + " - " + $lastErr) }
    else { Write-Log ("进程规则已生效: " + $Exe + " 优先级=" + $ruleItem.priority + " 核心=" + (Format-CoreList -Mask $mask) + " 实例=" + $inst.Count) }
    return @{ Ok = $ok; Fail = $fail; Running = $inst.Count; Err = $lastErr }
}

function Apply-AllProcessRules {
    $rules = Load-ProcessRules
    $ok = 0; $fail = 0
    $table = New-ProcessTable      # 只枚举一次进程表，N 条规则共用
    foreach ($it in @($rules.items)) {
        $r = Apply-ProcessRule -Exe $it.exe -Rule $it -ProcTable $table
        $ok += $r.Ok
        $fail += $r.Fail
    }
    return @{ Ok = $ok; Fail = $fail; Rules = @($rules.items).Count }
}

# 界面用：每条规则的当前状态（已生效 / 未运行 / 部分生效）
function Get-ProcessRuleStatus {
    param($Rule, $Table)
    $inst = @(Get-ProcessInstances -Exe $Rule.exe -Table $Table)
    if ($inst.Count -eq 0) { return "未运行" }
    $wantMask = [uint64]0
    if ($Rule.cores -and @($Rule.cores).Count -gt 0) { $wantMask = ConvertTo-CoreMask -Cores @($Rule.cores) }
    $hit = 0
    foreach ($p in $inst) {
        $st = Get-ProcessRuntimeState -ProcessId $p.Id
        if (-not $st) { continue }
        $okP = (-not $Rule.priority) -or ($st.PriorityKey -eq $Rule.priority)
        $okA = ($wantMask -eq 0) -or ($st.Affinity -eq $wantMask)
        if ($okP -and $okA) { $hit++ }
    }
    if ($hit -eq $inst.Count) { return "已生效" }
    if ($hit -eq 0) { return "待应用" }
    return ("部分生效 " + $hit + "/" + $inst.Count)
}
