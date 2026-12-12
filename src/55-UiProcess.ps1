# 自绘文本输入小窗：替代 VB InputBox（深色模式下 VB 那个是亮白框，且无校验提示）
function Show-TextInput {
    param([string]$Title, [string]$Prompt, [string]$DefaultText = "")
    $T = $Global:T
    $form = New-Object System.Windows.Forms.Form
    $form.Text = $Title
    $form.FormBorderStyle = "FixedDialog"
    $form.MaximizeBox = $false; $form.MinimizeBox = $false
    $form.StartPosition = "CenterParent"
    $form.BackColor = $T.Bg
    $form.ForeColor = $T.Text
    $form.Font = $Global:F.Sub
    $form.AutoScaleMode = "None"
    $form.ClientSize = New-Object System.Drawing.Size((P 380), (P 168))

    $lbl = New-Object System.Windows.Forms.Label
    $lbl.Text = $Prompt
    $lbl.Location = New-Object System.Drawing.Point((P 18), (P 14))
    $lbl.Size = New-Object System.Drawing.Size((P 344), (P 36))
    $lbl.ForeColor = $T.Sub
    $lbl.BackColor = $T.Bg
    $form.Controls.Add($lbl)

    $tb = New-Object System.Windows.Forms.TextBox
    $tb.Text = $DefaultText
    $tb.Location = New-Object System.Drawing.Point((P 18), (P 54))
    $tb.Size = New-Object System.Drawing.Size((P 344), (P 28))
    $tb.BackColor = $T.Card
    $tb.ForeColor = $T.Text
    $tb.Font = $Global:F.Mono
    $tb.BorderStyle = "FixedSingle"
    $form.Controls.Add($tb)

    $result = $null
    $btnOk = New-GhostButton -Parent $form -Text "确定" -X (P 148) -Y (P 104) -W (P 104) -H (P 34) -OnClick {
        $form.Tag.Result = $tb.Text
        $form.Close()
    }
    $btnCancel = New-GhostButton -Parent $form -Text "取消" -X (P 260) -Y (P 104) -W (P 104) -H (P 34) -OnClick {
        $form.Tag.Result = $null
        $form.Close()
    }
    $form.Tag = [PSCustomObject]@{ Result = $DefaultText }
    $form.AcceptButton = $btnOk
    $form.CancelButton = $btnCancel
    $form.Add_Shown({
        try {
            Set-TitleBarTheme -Form $this -Dark $Global:T.DarkTitle
            Set-WindowRounded -Form $this
        } catch { }
        $tb.SelectAll()
        $tb.Focus()
    })
    # 点 X 视为取消（Tag.Result 默认是初始文本，会被误当确定）——关闭时若未经按钮确认则置空
    $confirmed = $false
    $btnOk.Add_Click({ $confirmed = $true })
    $form.Add_FormClosing({ if (-not $confirmed) { $form.Tag.Result = $null } })
    [void]$form.ShowDialog()
    return $form.Tag.Result
}

# ============================================================
#  55-UiProcess —— 进程优先级 / 核心分配窗口
#
#  列表 = 正在运行的进程 ∪ 已保存规则里的离线条目。
#  只列运行中的话，设过规则但当前没启动的程序在界面上永远看不到、也就删不掉。
# ============================================================

function Get-ProcessManagerData {
    $rules = Load-ProcessRules
    $ruleMap = @{}
    foreach ($it in @($rules.items)) {
        # 键统一用不含扩展名的小写名：规则里存 "game.exe"，Get-Process 给的是 "game"，
        # 旧版两边各用各的写法，运行中的程序永远匹配不到规则。
        if ($it.exe) { $ruleMap[(Get-ProcessRuleKey $it.exe)] = $it }
    }

    $byName = @{}
    try {
        foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
            if (-not $p.Path) { continue }
            if ($p.Path -notlike "*.exe") { continue }
            $k = Get-ProcessRuleKey $p.ProcessName
            if (-not $byName.ContainsKey($k)) { $byName[$k] = @() }
            $byName[$k] += $p
        }
    } catch { }

    $list = @()
    $seen = @{}
    foreach ($k in @($byName.Keys)) {
        $inst = @($byName[$k])
        if ($inst.Count -eq 0) { continue }
        $first = $inst[0]
        if (Test-ProcExcluded -ExeName $first.ProcessName) { continue }
        $seen[$k] = $true
        $disp = Get-AppDisplayName -ExePath $first.Path -ProcName $first.ProcessName
        $live = $null
        try { $live = Get-ProcessRuntimeState -ProcessId $first.Id } catch { }
        $list += [PSCustomObject]@{
            Exe     = ($first.ProcessName + ".exe")
            Path    = $first.Path
            Name    = $disp.Name
            Running = $inst.Count
            Rule    = $ruleMap[$k]
            Live    = $live
        }
    }

    # 规则里存在、但当前没在跑的条目
    foreach ($k in @($ruleMap.Keys)) {
        if ($seen.ContainsKey($k)) { continue }
        $it = $ruleMap[$k]
        $base = [System.IO.Path]::GetFileNameWithoutExtension($it.exe)
        $disp = Get-AppDisplayName -ExePath $null -ProcName $base
        $list += [PSCustomObject]@{
            Exe = $it.exe; Path = ""; Name = $disp.Name; Running = 0; Rule = $it; Live = $null
        }
    }

    return @($list | Sort-Object -Property @{ Expression = { if ($_.Running -gt 0) { 0 } else { 1 } } }, Name)
}

function Refresh-ProcessManagerList {
    param([string]$KeepExe, [string]$FilterText)
    $lv = $Global:ProcMgrList
    if (-not $lv) { return }
    $T = $Global:T
    # 图标缓存跨刷新保留：清空 ImageList.Images 会让仍持有索引的行在 WndProc 里空引用崩溃
    if ($null -eq $Global:ProcMgrIconCache) { $Global:ProcMgrIconCache = @{} }
    # 过滤词优先取本次参数，其次取搜索框当前文本（刷新按钮等路径不传参时仍按框里内容过滤）
    $kw = $FilterText
    if ($null -eq $kw -and $Global:ProcMgrFilter) { $kw = [string]$Global:ProcMgrFilter.Text }
    $kw = ([string]$kw).Trim().ToLowerInvariant()
    $lv.BeginUpdate()
    try {
        $lv.Items.Clear()
        $Global:ProcMgrData = @{}
        $sel = $null
        $total = 0; $shown = 0
        foreach ($d in @(Get-ProcessManagerData)) {
            $total++
            if ($kw) {
                $hay = ($d.Exe + " " + $d.Name + " " + $d.Path).ToLowerInvariant()
                if ($hay.IndexOf($kw) -lt 0) { continue }
            }
            $shown++
            $key = $d.Exe.ToLowerInvariant()
            $Global:ProcMgrData[$key] = $d

            $imgIdx = -1
            if ($d.Path -and $lv.SmallImageList) {
                $pk = $d.Path.ToLowerInvariant()
                if ($Global:ProcMgrIconCache.ContainsKey($pk)) {
                    $imgIdx = $Global:ProcMgrIconCache[$pk]
                } else {
                    try {
                        $bmp = Get-ExeIcon -ExePath $d.Path
                        if ($bmp) {
                            $lv.SmallImageList.Images.Add($bmp)
                            $imgIdx = $lv.SmallImageList.Images.Count - 1
                            $Global:ProcMgrIconCache[$pk] = $imgIdx
                            # 不要 Dispose 原 Bitmap：ImageList 的句柄延迟到首次绘制才创建，
                            # 提前释放会在 ListView.WndProc 里空引用崩溃
                        }
                    } catch { }
                }
            }

            $prioText = "—"
            $prioKey = ""
            if ($d.Rule -and $d.Rule.priority) { $prioKey = [string]$d.Rule.priority }
            elseif ($d.Live) { $prioKey = $d.Live.PriorityKey }
            if ($prioKey) { $prioText = (Get-PriorityLevel -Key $prioKey).Label }

            $coreText = "—"
            if ($d.Rule -and $d.Rule.cores -and @($d.Rule.cores).Count -gt 0) {
                $coreText = Get-MaskLabel -Mask (ConvertTo-CoreMask -Cores @($d.Rule.cores))
            } elseif ($d.Live -and $d.Live.Affinity -ne 0) {
                $coreText = Get-MaskLabel -Mask ([uint64]$d.Live.Affinity)
            }

            $stateText = if ($d.Running -gt 0) { "运行中 " + $d.Running } else { "未运行" }

            $item = New-Object System.Windows.Forms.ListViewItem($d.Name)
            if ($imgIdx -ge 0) { $item.ImageIndex = $imgIdx }
            [void]$item.SubItems.Add($d.Exe)
            [void]$item.SubItems.Add($stateText)
            [void]$item.SubItems.Add($prioText)
            [void]$item.SubItems.Add($coreText)
            $item.Tag = $d.Exe
            if ($d.Running -eq 0) { $item.ForeColor = $Global:T.Faint }
            elseif ($d.Rule) { $item.ForeColor = $Global:T.Text }
            else { $item.ForeColor = $Global:T.Sub }
            $lv.Items.Add($item) | Out-Null
            if ($KeepExe -and $d.Exe -ieq $KeepExe) { $sel = $item }
        }
        if ($Global:ProcMgrCount) {
            if ($kw) { $Global:ProcMgrCount.Text = "显示 " + $shown + " / 共 " + $total + " 个" }
            else { $Global:ProcMgrCount.Text = "共 " + $total + " 个" }
        }
        if ($sel) { $sel.Selected = $true; $sel.Focused = $true; $lv.EnsureVisible($sel.Index) }
    } finally { $lv.EndUpdate() }
}

# 把选中行载入下方编辑器
function Update-ProcessEditor {
    $Global:ProcMgrDirty = $false
    $lv = $Global:ProcMgrList
    if (-not $lv -or $lv.SelectedItems.Count -eq 0) {
        $Global:ProcMgrEditExe = ""
        return
    }
    $exe = [string]$lv.SelectedItems[0].Tag
    $Global:ProcMgrEditExe = $exe
    $d = $Global:ProcMgrData[$exe.ToLowerInvariant()]
    if (-not $d) { return }

    $cbP = $Global:ProcMgrPrio
    $cbC = $Global:ProcMgrCore
    $cbP.SelectedIndex = -1
    $cbC.SelectedIndex = -1

    # 优先级：有规则用规则值，没有就显示实时值（但"不改"仍可保存）
    $wantP = ""
    if ($d.Rule -and $d.Rule.priority) { $wantP = [string]$d.Rule.priority }
    elseif ($d.Live) { $wantP = $d.Live.PriorityKey }
    for ($i = 0; $i -lt $cbP.Items.Count; $i++) {
        if ($cbP.Items[$i].Key -eq $wantP) { $cbP.SelectedIndex = $i; break }
    }
    if ($cbP.SelectedIndex -lt 0) { $cbP.SelectedIndex = 0 }

    # 核心：规则掩码 / 实时掩码 / 全部
    $wantMask = [uint64]0
    if ($d.Rule -and $d.Rule.cores -and @($d.Rule.cores).Count -gt 0) { $wantMask = ConvertTo-CoreMask -Cores @($d.Rule.cores) }
    elseif ($d.Live) { $wantMask = [uint64]$d.Live.Affinity }

    $cbC.Items.Clear()
    $topo = Get-CpuTopology
    [void]$cbC.Items.Add([PSCustomObject]@{ Key = "keep"; Label = "不改（跟随系统）"; Mask = [uint64]0 })
    foreach ($p in @(Get-CorePresets)) {
        [void]$cbC.Items.Add([PSCustomObject]@{ Key = $p.Key; Label = $p.Label; Mask = $p.Mask })
    }
    if ($wantMask -ne 0 -and $wantMask -ne $topo.AllMask) {
        $matched = $false
        foreach ($i in 0..($cbC.Items.Count - 1)) {
            if ($cbC.Items[$i].Mask -eq $wantMask) { $matched = $true; break }
        }
        if (-not $matched) {
            [void]$cbC.Items.Add([PSCustomObject]@{ Key = "custom"; Label = ("自定义 " + (Format-CoreList -Mask $wantMask)); Mask = $wantMask })
        }
    }
    $cbC.Items.Add([PSCustomObject]@{ Key = "custom"; Label = "自定义编号…"; Mask = [uint64]0 }) | Out-Null

    $cbC.SelectedIndex = 0
    for ($i = 0; $i -lt $cbC.Items.Count; $i++) {
        if ([uint64]$cbC.Items[$i].Mask -eq $wantMask -and $wantMask -ne 0) { $cbC.SelectedIndex = $i; break }
    }

    $Global:ProcMgrSelName.Text = $d.Name
    $Global:ProcMgrSelSub.Text = if ($d.Path) { $d.Path } else { "已保存规则，当前未运行" }
}

function Show-ProcessManager {
    $T = $Global:T
    $topo = Get-CpuTopology

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "进程优先级与核心分配"
    $form.ClientSize = New-Object System.Drawing.Size((P 880), (P 610))
    $form.FormBorderStyle = "Sizable"
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.StartPosition = "CenterParent"
    $form.MinimumSize = New-Object System.Drawing.Size((P 760), (P 520))
    $form.BackColor = $T.Bg
    $form.ForeColor = $T.Text
    $form.Font = $Global:F.Sub
    $form.AutoScaleMode = "None"
    $Global:ProcMgrForm = $form

    # ---- 顶部说明条 ----
    $hybridText = if ($topo.HasHybrid) { "本机为混合架构，" + $topo.Logical + " 个逻辑处理器已按系统标记分组。" } else { "本机 " + $topo.Logical + " 个逻辑处理器。" }
    $hint = New-Object System.Windows.Forms.Panel
    $hint.Location = New-Object System.Drawing.Point((P 24), (P 16))
    $hint.Size = New-Object System.Drawing.Size((P 832), (P 44))
    $hint.BackColor = $T.Bg
    $hint.Anchor = "Top,Left,Right"
    Enable-DoubleBuffer -Control $hint
    $hint.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T2 = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        $cw = $s.Width - (P 2); $ch = $s.Height - (P 4)
        $path = New-RoundPath (P 1) (P 1) $cw $ch (P 10)
        $b = New-Object System.Drawing.SolidBrush (WithAlpha $T2.Purple 16)
        $g.FillPath($b, $path); $b.Dispose()
        $pen = New-Object System.Drawing.Pen((WithAlpha $T2.Purple 70), [float](P 1))
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
        Draw-IconByName $g "chip" (P 22) ([int]($s.Height / 2)) (P 16) $T2.Purple
        $line1 = $s.Tag.L1
        $line2 = $s.Tag.L2
        [System.Windows.Forms.TextRenderer]::DrawText($g, $line1, $Global:F.Pill,
            (New-Object System.Drawing.Rectangle (P 40), (P 5), ($cw - (P 52)), (P 18)), $T2.Text, $TF_VCENTER)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $line2, $Global:F.Tiny,
            (New-Object System.Drawing.Rectangle (P 40), (P 22), ($cw - (P 52)), (P 18)), $T2.Sub, $TF_VCENTER)
    })
    $hint.Tag = [PSCustomObject]@{
        L1 = $hybridText + "优先级与核心分配只作用于进程，不影响电源方案。"
        L2 = "「保存并应用」= 记住这条规则 + 立刻对正在运行的实例生效；程序重开后点「全部应用」即可恢复。"
    }
    $form.Controls.Add($hint)

    # ---- 过滤行 ----
    $lblFilter = New-Object System.Windows.Forms.Label
    $lblFilter.Text = "搜索"
    $lblFilter.Location = New-Object System.Drawing.Point((P 24), (P 68))
    $lblFilter.Size = New-Object System.Drawing.Size((P 44), (P 24))
    $lblFilter.ForeColor = $T.Sub
    $lblFilter.BackColor = $T.Bg
    $lblFilter.Font = $Global:F.Tiny
    $form.Controls.Add($lblFilter)
    $tbFilter = New-Object System.Windows.Forms.TextBox
    $tbFilter.Location = New-Object System.Drawing.Point((P 68), (P 66))
    $tbFilter.Size = New-Object System.Drawing.Size((P 300), (P 26))
    $tbFilter.BackColor = $T.Card
    $tbFilter.ForeColor = $T.Text
    $tbFilter.Font = $Global:F.Sub
    $tbFilter.BorderStyle = "FixedSingle"
    $form.Controls.Add($tbFilter)
    $Global:ProcMgrFilter = $tbFilter
    $lblCnt = New-Object System.Windows.Forms.Label
    $lblCnt.Location = New-Object System.Drawing.Point((P 380), (P 68))
    $lblCnt.Size = New-Object System.Drawing.Size((P 240), (P 24))
    $lblCnt.ForeColor = $T.Faint
    $lblCnt.BackColor = $T.Bg
    $lblCnt.Font = $Global:F.Tiny
    $form.Controls.Add($lblCnt)
    $Global:ProcMgrCount = $lblCnt

    # ---- 列表 ----
    $card = New-Object System.Windows.Forms.Panel
    $card.Location = New-Object System.Drawing.Point((P 24), (P 98))
    $card.Size = New-Object System.Drawing.Size((P 832), (P 298))
    $card.BackColor = $T.Card
    $card.Anchor = "Top,Bottom,Left,Right"
    $form.Controls.Add($card)

    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = "Details"
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.GridLines = $false
    $lv.HeaderStyle = "Nonclickable"
    $lv.HideSelection = $false
    $lv.ShowItemToolTips = $true
    $lv.BackColor = $T.Card
    $lv.ForeColor = $T.Text
    $lv.BorderStyle = "None"
    $lv.Font = $Global:F.Sub
    $lv.Location = New-Object System.Drawing.Point((P 10), (P 10))
    $lv.Size = New-Object System.Drawing.Size((P 812), (P 278))
    $lv.Anchor = "Top,Bottom,Left,Right"
    $card.Controls.Add($lv)

    $imgList = New-Object System.Windows.Forms.ImageList
    $imgList.ImageSize = New-Object System.Drawing.Size((P 20), (P 20))
    $imgList.ColorDepth = "Depth32Bit"
    $lv.SmallImageList = $imgList

    [void]$lv.Columns.Add("程序名称", (P 236))
    [void]$lv.Columns.Add("进程名", (P 148))
    [void]$lv.Columns.Add("状态", (P 92))
    [void]$lv.Columns.Add("优先级", (P 96))
    [void]$lv.Columns.Add("核心分配", (P 232))
    $Global:ProcMgrList = $lv
    $Global:ProcMgrData = @{}
    $Global:ProcMgrIconCache = @{}

    # ---- 编辑卡片 ----
    $edit = New-Object System.Windows.Forms.Panel
    $edit.Location = New-Object System.Drawing.Point((P 24), (P 406))
    $edit.Size = New-Object System.Drawing.Size((P 832), (P 122))
    $edit.BackColor = $T.Card
    $edit.Anchor = "Bottom,Left,Right"
    $form.Controls.Add($edit)

    $lblName = New-Object System.Windows.Forms.Label
    $lblName.Text = "未选择"
    $lblName.Location = New-Object System.Drawing.Point((P 14), (P 10))
    $lblName.Size = New-Object System.Drawing.Size((P 360), (P 22))
    $lblName.ForeColor = $T.Text
    $lblName.Font = $Global:F.Pill
    $edit.Controls.Add($lblName)
    $Global:ProcMgrSelName = $lblName

    $lblSub = New-Object System.Windows.Forms.Label
    $lblSub.Text = ""
    $lblSub.Location = New-Object System.Drawing.Point((P 14), (P 32))
    $lblSub.Size = New-Object System.Drawing.Size((P 560), (P 18))
    $lblSub.ForeColor = $T.Faint
    $lblSub.Font = $Global:F.Tiny
    $edit.Controls.Add($lblSub)
    $Global:ProcMgrSelSub = $lblSub

    $lblP = New-Object System.Windows.Forms.Label
    $lblP.Text = "优先级"
    $lblP.Location = New-Object System.Drawing.Point((P 14), (P 62))
    $lblP.Size = New-Object System.Drawing.Size((P 52), (P 24))
    $lblP.ForeColor = $T.Sub
    $edit.Controls.Add($lblP)

    $cbP = New-Object System.Windows.Forms.ComboBox
    $cbP.DropDownStyle = "DropDownList"
    $cbP.Location = New-Object System.Drawing.Point((P 68), (P 58))
    $cbP.Size = New-Object System.Drawing.Size((P 168), (P 26))
    $cbP.FlatStyle = "Flat"
    $cbP.BackColor = $T.Bg
    $cbP.ForeColor = $T.Text
    $cbP.Font = $Global:F.Sub
    [void]$cbP.Items.Add([PSCustomObject]@{ Key = ""; Label = "（不改）" })
    foreach ($lv2 in $Global:PRIO_LEVELS) {
        [void]$cbP.Items.Add([PSCustomObject]@{ Key = $lv2.Key; Label = $lv2.Label + " - " + $lv2.Hint })
    }
    $cbP.DisplayMember = "Label"
    $cbP.SelectedIndex = 0
    $edit.Controls.Add($cbP)
    $Global:ProcMgrPrio = $cbP

    $lblC = New-Object System.Windows.Forms.Label
    $lblC.Text = "核心"
    $lblC.Location = New-Object System.Drawing.Point((P 250), (P 62))
    $lblC.Size = New-Object System.Drawing.Size((P 40), (P 24))
    $lblC.ForeColor = $T.Sub
    $edit.Controls.Add($lblC)

    $cbC = New-Object System.Windows.Forms.ComboBox
    $cbC.DropDownStyle = "DropDownList"
    $cbC.Location = New-Object System.Drawing.Point((P 292), (P 58))
    $cbC.Size = New-Object System.Drawing.Size((P 226), (P 26))
    $cbC.FlatStyle = "Flat"
    $cbC.BackColor = $T.Bg
    $cbC.ForeColor = $T.Text
    $cbC.Font = $Global:F.Sub
    [void]$cbC.Items.Add([PSCustomObject]@{ Key = "keep"; Label = "不改（跟随系统）"; Mask = [uint64]0 })
    foreach ($p in @(Get-CorePresets)) {
        [void]$cbC.Items.Add([PSCustomObject]@{ Key = $p.Key; Label = $p.Label; Mask = $p.Mask })
    }
    [void]$cbC.Items.Add([PSCustomObject]@{ Key = "custom"; Label = "自定义编号…"; Mask = [uint64]0 })
    $cbC.DisplayMember = "Label"
    $cbC.SelectedIndex = 0
    $edit.Controls.Add($cbC)
    $Global:ProcMgrCore = $cbC

    $btnSave = New-GhostButton -Parent $edit -Text "保存并应用" -X (P 530) -Y (P 54) -W (P 140) -H (P 34) -OnClick {
        $exe = $Global:ProcMgrEditExe
        if (-not $exe) {
            Set-Toast "请先在列表里选一个程序" "info"
            return
        }
        $pItem = $Global:ProcMgrPrio.SelectedItem
        $cItem = $Global:ProcMgrCore.SelectedItem
        $prioKey = if ($pItem) { [string]$pItem.Key } else { "" }
        $mask = [uint64]0
        if ($cItem) { $mask = [uint64]$cItem.Mask }
        $cores = @()
        if ($cItem -and $cItem.Key -eq "custom") {
            $seed = if ($mask -ne 0) { Format-CoreList -Mask $mask } else { "0-3" }
            $coreSpec = Show-TextInput -Title "自定义核心分配" -Prompt ("输入要使用的核心编号（0-" + ($Global:ProcMgrTopoLogical - 1) + "）。例：0-3,8,10-11") -DefaultText $seed
            if ([string]::IsNullOrWhiteSpace($coreSpec)) { return }   # 取消 → 不动
            $cores = @(ConvertFrom-CoreString -Text $coreSpec)
            if ($cores.Count -eq 0) {
                $Global:ProcMgrDirty = $true
                Set-Toast ("没有识别到有效的核心编号（可用范围 0-" + ($Global:ProcMgrTopoLogical - 1) + "）") "warn"
                return
            }
        } elseif ($mask -ne 0) {
            $cores = @(Get-MaskCoreList -Mask $mask)
        }
        $name = $Global:ProcMgrData[$exe.ToLowerInvariant()].Name
        if (-not (Set-ProcessRule -Exe $exe -Priority $prioKey -Cores $cores -Label $name)) {
            Set-Toast "规则保存失败，详见日志" "warn"
            return
        }
        $r = Apply-ProcessRule -Exe $exe
        Refresh-ProcessManagerList -KeepExe $exe
        Update-ProcessEditor
        if ($r.Running -eq 0) {
            Set-Toast ("规则已保存 · " + $exe + " 当前未运行，启动后点「全部应用」生效") "info"
        } elseif ($r.Fail -gt 0) {
            Set-Toast ("已保存，但有 " + $r.Fail + " 个实例未生效：" + $r.Err) "warn"
        } else {
            Set-Toast ("已应用 · " + $exe + " · " + $r.Ok + " 个实例") "ok"
        }
    }
    $Global:ProcMgrTopoLogical = $topo.Logical

    $btnDel = New-GhostButton -Parent $edit -Text "移除规则" -X (P 678) -Y (P 54) -W (P 140) -H (P 34) -OnClick {
        $exe = $Global:ProcMgrEditExe
        if (-not $exe) { return }
        $d = $Global:ProcMgrData[$exe.ToLowerInvariant()]
        if (-not $d -or -not $d.Rule) {
            Set-Toast "这个程序还没有保存过规则" "info"
            return
        }
        $r = Show-Confirm -Title "移除规则" -Message ("确定移除 " + $exe + " 的优先级/核心规则？`r`n`r`n正在运行的进程不会被改动，只是以后不再自动应用这条规则。") -Buttons @("移除","取消")
        if ($r -ne "移除") { return }
        [void](Remove-ProcessRule -Exe $exe)
        [void](Remove-ProcessBackupEntry -Exe $exe)
        Refresh-ProcessManagerList -KeepExe $exe
        Update-ProcessEditor
        Set-Toast ("已移除规则 · " + $exe + "（不会改变正在运行的进程）") "ok"
    }

    # ---- 底栏按钮 ----
    $barY = 542
    New-GhostButton -Parent $form -Text "刷新列表" -X (P 24) -Y (P $barY) -W (P 120) -H (P 36) -OnClick {
        Refresh-ProcessManagerList
        Update-ProcessEditor
    } | Out-Null

    New-GhostButton -Parent $form -Text "全部应用" -X (P 152) -Y (P $barY) -W (P 120) -H (P 36) -OnClick {
        $r = Apply-AllProcessRules
        Refresh-ProcessManagerList
        Update-ProcessEditor
        if ($r.Rules -eq 0) { Set-Toast "还没有保存任何规则" "info" }
        elseif ($r.Fail -gt 0) { Set-Toast ("已应用 " + $r.Ok + " 个实例，失败 " + $r.Fail + " 个（提权进程需管理员）") "warn" }
        else { Set-Toast ("已按规则应用 " + $r.Ok + " 个实例（共 " + $r.Rules + " 条规则）") "ok" }
    } | Out-Null

    $btnRestore = New-GhostButton -Parent $form -Text "还原上次设置" -X (P 280) -Y (P $barY) -W (P 130) -H (P 36) -OnClick {
        $info = Get-ProcessBackupInfo
        if (-not $info) {
            Set-Toast "还没有可还原的记录（第一次对某个程序设过优先级/核心后才会生成）" "info"
            return
        }
        $r = Show-Confirm -Title "还原进程设置" -Message ("将把 " + @($info.items).Count + " 个程序恢复为 " + $info.savedAt + " 之前的优先级与核心设置。`r`n`r`n注意：只对当前正在运行的程序生效，已保存的规则不会删除。") -Buttons @("确定还原","取消") -Accent $Global:T.Purple -Icon "history"
        if ($r -ne "确定还原") { return }
        $n = Restore-ProcessBackup
        Clear-ProcessBackup
        Refresh-ProcessManagerList
        Update-ProcessEditor
        Set-Toast ("已还原 " + $n + " 个程序的设置") "ok"
    }

    New-GhostButton -Parent $form -Text "关闭" -X (P 756) -Y (P $barY) -W (P 100) -H (P 36) -OnClick {
        $Global:ProcMgrForm.Close()
    } | Out-Null

    # 脏检查：选了与当前规则不同的值（下拉改动）记 dirty，切换到别的行前先确认放弃
    $markDirty = {
        if (-not $Global:ProcMgrEditExe) { return }
        $d = $Global:ProcMgrData[$Global:ProcMgrEditExe.ToLowerInvariant()]
        if (-not $d) { return }
        $wantP = ""
        if ($d.Rule -and $d.Rule.priority) { $wantP = [string]$d.Rule.priority }
        elseif ($d.Live) { $wantP = $d.Live.PriorityKey }
        $curP = ""
        if ($Global:ProcMgrPrio.SelectedItem) { $curP = [string]$Global:ProcMgrPrio.SelectedItem.Key }
        $wantMask = [uint64]0
        if ($d.Rule -and $d.Rule.cores -and @($d.Rule.cores).Count -gt 0) { $wantMask = ConvertTo-CoreMask -Cores @($d.Rule.cores) }
        elseif ($d.Live) { $wantMask = [uint64]$d.Live.Affinity }
        $curMask = [uint64]0
        if ($Global:ProcMgrCore.SelectedItem) { $curMask = [uint64]$Global:ProcMgrCore.SelectedItem.Mask }
        $Global:ProcMgrDirty = (($curP -ne $wantP) -or ($curMask -ne $wantMask))
    }
    $cbP.Add_SelectedIndexChanged($markDirty)
    $cbC.Add_SelectedIndexChanged($markDirty)
    $lv.Add_SelectedIndexChanged({
        if ($Global:ProcMgrDirty) {
            $r = Show-Confirm -Title "放弃未保存的修改？" -Message "优先级/核心下拉框里的改动还没保存，切换到别的程序会丢失这些改动。`r`n`r`n确定放弃并切换吗？" -Buttons @("放弃切换","留在当前")
            if ($r -ne "放弃切换") {
                # 留在当前：把选中行弹回去（程序化回滚会再触发本事件，用标志位短路）
                if (-not $Global:ProcMgrReverting) {
                    $Global:ProcMgrReverting = $true
                    try {
                        foreach ($it in $lv.Items) {
                            if ([string]$it.Tag -ieq $Global:ProcMgrEditExe) { $it.Selected = $true; break }
                        }
                    } finally { $Global:ProcMgrReverting = $false }
                }
                return
            }
        }
        if ($Global:ProcMgrReverting) { return }
        Update-ProcessEditor
    })
    $lv.Add_DoubleClick({
        if ($Global:ProcMgrList.SelectedItems.Count -gt 0) {
            # 双击 = 直接应用该行已保存的规则（没有规则则提示先选）
            $exe = [string]$Global:ProcMgrList.SelectedItems[0].Tag
            $d = $Global:ProcMgrData[$exe.ToLowerInvariant()]
            if ($d -and $d.Rule) {
                $r = Apply-ProcessRule -Exe $exe
                Refresh-ProcessManagerList -KeepExe $exe
                Update-ProcessEditor
                if ($r.Fail -gt 0) { Set-Toast ("部分实例未生效：" + $r.Err) "warn" }
                else { Set-Toast ("已应用 · " + $exe) "ok" }
            } else {
                Set-Toast "先选优先级/核心，再点「保存并应用」" "info"
            }
        }
    })

    $tbFilter.Add_TextChanged({ Refresh-ProcessManagerList })
    Add-ListViewSorting $lv
    $btnSave.Anchor = "Bottom,Right"
    $btnDel.Anchor = "Bottom,Right"
    $form.Add_Shown({
        try {
            Set-TitleBarTheme -Form $this -Dark $Global:T.DarkTitle
            Set-WindowRounded -Form $this
        } catch { }
    })
    Refresh-ProcessManagerList
    [void]$form.ShowDialog()
    $Global:ProcMgrForm = $null
    $Global:ProcMgrList = $null
    $Global:ProcMgrFilter = $null
    $Global:ProcMgrCount = $null
}
