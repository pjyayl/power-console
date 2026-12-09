<#
  自检脚本：不需要管理员权限，也不会改动任何设置。
  用法： powershell -ExecutionPolicy Bypass -File .\tests\Run-Tests.ps1
#>
$ErrorActionPreference = "Continue"
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$fail = 0
function Check($name, $ok, $detail = "") {
    if ($ok) { Write-Host ("  PASS " + $name) -ForegroundColor DarkGreen }
    else { Write-Host ("  FAIL " + $name + "  " + $detail) -ForegroundColor Red; $script:fail++ }
}

Write-Host "1) 语法解析" -ForegroundColor Cyan
$files = Get-ChildItem -Path $root -Recurse -Filter *.ps1
foreach ($f in $files) {
    $e = $null; $t = $null
    [void][System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$t, [ref]$e)
    Check $f.Name (-not ($e -and $e.Count)) ($(if ($e) { $e[0].Message } else { "" }))
}

Write-Host "2) modes.json 合法性" -ForegroundColor Cyan
$modesPath = Join-Path $root "config\modes.json"
$modes = $null
try { $modes = (Get-Content -LiteralPath $modesPath -Raw -Encoding UTF8 | ConvertFrom-Json) } catch { }
Check "可解析" ($null -ne $modes)
if ($modes) {
    foreach ($m in $modes.modes.PSObject.Properties) {
        $v = $m.Value
        Check ($m.Name + " 有 configKey") ([bool]$v.configKey)
        Check ($m.Name + " 有 ac 或 dc") ([bool]($v.ac -or $v.dc))
    }
}

Write-Host "3) 每个配置键都有 GUID 映射" -ForegroundColor Cyan
# 只取 $PWR_MAP 的键名，不执行任何写操作
$powerSrc = Get-Content -LiteralPath (Join-Path $root "src\20-Power.ps1") -Raw -Encoding UTF8
$mapped = @()
[regex]::Matches($powerSrc, '(?m)^\s*"([A-Z]+\.[A-Z_]+)"\s*=\s*@\(') | ForEach-Object { $mapped += $_.Groups[1].Value }
foreach ($m in $modes.modes.PSObject.Properties) {
    foreach ($side in @("ac", "dc")) {
        $vals = $m.Value.$side
        if (-not $vals) { continue }
        foreach ($p in $vals.PSObject.Properties) {
            Check ($m.Name + "/" + $side + "/" + $p.Name) ($mapped -contains $p.Name)
        }
    }
    if ($m.Value.oem) {
        foreach ($p in $m.Value.oem.PSObject.Properties) {
            Check ($m.Name + "/oem/" + $p.Name) ($mapped -contains $p.Name)
        }
    }
}

Write-Host "4) 逐项读回比对（需要先切换过一次模式）" -ForegroundColor Cyan
$entry = Join-Path $root "PowerConsole.ps1"
# 放到子进程里跑，这样 $LASTEXITCODE 才是它自己的退出码（同进程里会被 powercfg 的退出码污染）
# 退出码：0=全部相符  1=有项不符  2=没有任何可校验项（方案还没创建）
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $entry -Verify
if ($LASTEXITCODE -eq 1) { $fail++ }
elseif ($LASTEXITCODE -eq 2) { Write-Host "  SKIP 方案尚未创建，本次不做读回比对（先运行 -Mode game 再执行）" -ForegroundColor DarkYellow }
elseif ($LASTEXITCODE -ne 0) { $fail++ }

Write-Host "5) 进程 / 自动切换模块（只读检查）" -ForegroundColor Cyan
# 判据必须是"函数是否已定义"，不能看 NativeApi 类型是否已加载：
# 类型在会话里存在时旧写法会跳过 dot-source，后面 Get-CpuTopology 等函数全部未定义，5) 段全挂。
if (-not (Get-Command Get-CpuTopology -ErrorAction SilentlyContinue)) {
    foreach ($f in @("00-Bootstrap", "10-Storage", "20-Power", "30-Modes", "40-Gpu", "45-Process", "80-Auto")) {
        . (Join-Path $root ("src\" + $f + ".ps1"))
    }
}
$topo = Get-CpuTopology
Check "CPU 拓扑可读" (($topo.AllMask -ne 0) -and ($topo.Logical -gt 0)) ("logical=" + $topo.Logical)
Check "核心字符串解析" (@(ConvertFrom-CoreString "0-3,8,10-11").Count -eq 7)
Check "掩码往返一致" ((Format-CoreList -Mask (ConvertTo-CoreMask -Cores @(0, 1, 2, 3, 8, 10, 11))) -eq "0-3,8,10-11")
Check "系统关键进程被排除" (Test-ProcExcluded "lsass.exe")
Check "普通进程不被排除" (-not (Test-ProcExcluded "cs2.exe"))
Check "优先级档位齐全" (@($Global:PRIO_LEVELS).Count -eq 6)
Check "自动规则默认值" ((New-DefaultAutoRules).powerLine.ac -eq "game")
Check "空闲秒数可读" ((Get-IdleSeconds) -ge 0)
$fgOk = $true
try { $null = Get-ForegroundProcessName } catch { $fgOk = $false }
Check "前台进程接口可用" $fgOk
Check "守护状态可查" ($null -ne (Test-AutoDaemonRunning))

Write-Host "6) 显卡 / 规则键（只读检查）" -ForegroundColor Cyan
Check "显卡偏好注册表路径已定义" ($GPU_PREF_REG -match 'Software\\Microsoft\\DirectX\\UserGpuPreferences') ("实际=" + $GPU_PREF_REG)
Check "显卡排除目录已定义" (@($EXCLUDE_PATTERNS).Count -gt 0)
Check "系统目录被排除" (Test-IsExcluded "C:\Windows\System32\foo.exe")
$gpuList = @(Get-GpuList)
Check "显卡列表返回名称字符串" (($gpuList.Count -eq 0) -or ($gpuList[0] -is [string])) ("类型=" + $(if ($gpuList.Count -gt 0) { $gpuList[0].GetType().Name } else { "空" }))
Check "规则键归一化（game.exe = game）" ((Get-ProcessRuleKey "game.exe") -eq (Get-ProcessRuleKey "game"))

Write-Host ""
# 必须显式 exit：脚本里调用过 powershell.exe -Verify，$LASTEXITCODE 会留下 2（无可校验项）。
# GitHub Actions 的 powershell 包装器在结尾执行 exit $LASTEXITCODE，会把"全部通过"变成失败。
# 本地 powershell -File 直跑不会复现，只有 CI 会红 —— 所以这里写死成功码。
if ($fail -eq 0) { Write-Host "全部通过" -ForegroundColor Green; exit 0 } else { Write-Host ("失败 " + $fail + " 项") -ForegroundColor Red; exit 1 }
