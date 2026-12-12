# ============================================================
#  56-UiAuto —— 自动切换设置窗口
# ============================================================

function Get-ModeChoices {
    $list = @()
    foreach ($k in @("game", "ai", "saver")) {
        if ($Global:ModeCfg -and $Global:ModeCfg[$k]) {
            $list += [PSCustomObject]@{ Key = $k; Label = [string]$Global:ModeCfg[$k].label }
        }
    }
    $list += [PSCustomObject]@{ Key = "balanced"; Label = "平衡模式" }
    return $list
}

function Get-StartupShortcutPath {
    $startup = [Environment]::GetFolderPath("Startup")
    return (Join-Path $startup "PowerConsole 自动切换.lnk")
}

function Test-AutoStartupEnabled {
    return (Test-Path -LiteralPath (Get-StartupShortcutPath))
}

function Set-AutoStartup {
    param([bool]$Enable)
    $lnk = Get-StartupShortcutPath
    if (-not $Enable) {
        if (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -Force -ErrorAction SilentlyContinue }
        return $true
    }
    try {
        $entry = Join-Path $Global:APP_ROOT "PowerConsole.ps1"
        $sh = New-Object -ComObject WScript.Shell
        $s = $sh.CreateShortcut($lnk)
        $s.TargetPath = "powershell.exe"
        $s.Arguments = '-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $entry + '" -AutoDaemon'
        $s.WorkingDirectory = $Global:APP_ROOT
        $ico = Join-Path $Global:APP_ROOT "assets\PowerConsole.ico"
        if (Test-Path -LiteralPath $ico) { $s.IconLocation = $ico }
        $s.Description = "PowerConsole 自动切换守护"
        $s.Save()
        return $true
    } catch {
        Write-Log ("创建开机启动项失败: " + $_.Exception.Message)
        return $false
    }
}

function Show-AutoSwitcher {
    $T = $Global:T
    $rules = Load-AutoRules
    $modes = @(Get-ModeChoices)

    $form = New-Object System.Windows.Forms.Form
    $form.Text = "自动切换"
    $form.ClientSize = New-Object System.Drawing.Size((P 880), (P 596))
    $form.FormBorderStyle = "Sizable"
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.StartPosition = "CenterParent"
    $form.MinimumSize = New-Object System.Drawing.Size((P 780), (P 520))
    $form.BackColor = $T.Bg
    $form.ForeColor = $T.Text
    $form.Font = $Global:F.Sub
    $form.AutoScaleMode = "None"

    # ---- 说明条 ----
    $hint = New-Object System.Windows.Forms.Panel
    $hint.Location = New-Object System.Drawing.Point((P 24), (P 14))
    $hint.Size = New-Object System.Drawing.Size((P 832), (P 48))
    $hint.BackColor = $T.Bg
    Enable-DoubleBuffer -Control $hint
    $hint.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T2 = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        $cw = $s.Width - (P 2); $ch = $s.Height - (P 4)
        $path = New-RoundPath (P 1) (P 1) $cw $ch (P 10)
        $b = New-Object System.Drawing.SolidBrush (WithAlpha $T2.AI 16)
        $g.FillPath($b, $path); $b.Dispose()
        $pen = New-Object System.Drawing.Pen((WithAlpha $T2.AI 70), [float](P 1))
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
        Draw-IconByName $g "refresh" (P 22) ([int]($s.Height / 2)) (P 16) $T2.AI
        [System.Windows.Forms.TextRenderer]::DrawText($g, "按「插电 / 电池 / 指定程序 / 空闲」自动切换电源方案。", $Global:F.Pill,
            (New-Object System.Drawing.Rectangle (P 40), (P 4), ($cw - (P 52)), (P 18)), $T2.Text, $TF_VCENTER)
        [System.Windows.Forms.TextRenderer]::DrawText($g, "只有触发条件变化时才切；关掉本窗口不影响后台守护。", $Global:F.Tiny,
            (New-Object System.Drawing.Rectangle (P 40), (P 22), ($cw - (P 52)), (P 18)), $T2.Sub, $TF_VCENTER)
    })
    $form.Controls.Add($hint)

    # ---- 卡片一：电源线 ----
    $card1 = New-Object System.Windows.Forms.Panel
    $card1.Location = New-Object System.Drawing.Point((P 24), (P 70))
    $card1.Size = New-Object System.Drawing.Size((P 832), (P 128))
    $card1.BackColor = $T.Card
    $card1.Anchor = "Top,Left,Right"
    $form.Controls.Add($card1)

    $chk = New-Object System.Windows.Forms.CheckBox
    $chk.Text = "启用自动切换"
    $chk.Location = New-Object System.Drawing.Point((P 16), (P 12))
    $chk.Size = New-Object System.Drawing.Size((P 180), (P 24))
    $chk.ForeColor = $T.Text
    $chk.BackColor = $T.Card
    $chk.Font = $Global:F.Sub
    $chk.Checked = [bool]$rules.enabled
    $card1.Controls.Add($chk)

    $lbl1 = New-Object System.Windows.Forms.Label
    $lbl1.Text = "插电时切到"
    $lbl1.Location = New-Object System.Drawing.Point((P 16), (P 50))
    $lbl1.Size = New-Object System.Drawing.Size((P 90), (P 24))
    $lbl1.ForeColor = $T.Sub
    $lbl1.BackColor = $T.Card
    $card1.Controls.Add($lbl1)

    $cbAc = New-Object System.Windows.Forms.ComboBox
    $cbAc.DropDownStyle = "DropDownList"
    $cbAc.Location = New-Object System.Drawing.Point((P 108), (P 46))
    $cbAc.Size = New-Object System.Drawing.Size((P 150), (P 26))
    $cbAc.FlatStyle = "Flat"
    $cbAc.BackColor = $T.Bg
    $cbAc.ForeColor = $T.Text
    foreach ($m in $modes) { [void]$cbAc.Items.Add($m) }
    $cbAc.DisplayMember = "Label"
    $card1.Controls.Add($cbAc)

    $lbl2 = New-Object System.Windows.Forms.Label
    $lbl2.Text = "电池时切到"
    $lbl2.Location = New-Object System.Drawing.Point((P 292), (P 50))
    $lbl2.Size = New-Object System.Drawing.Size((P 90), (P 24))
    $lbl2.ForeColor = $T.Sub
    $lbl2.BackColor = $T.Card
    $card1.Controls.Add($lbl2)

    $cbDc = New-Object System.Windows.Forms.ComboBox
    $cbDc.DropDownStyle = "DropDownList"
    $cbDc.Location = New-Object System.Drawing.Point((P 384), (P 46))
    $cbDc.Size = New-Object System.Drawing.Size((P 150), (P 26))
    $cbDc.FlatStyle = "Flat"
    $cbDc.BackColor = $T.Bg
    $cbDc.ForeColor = $T.Text
    foreach ($m in $modes) { [void]$cbDc.Items.Add($m) }
    $cbDc.DisplayMember = "Label"
    $card1.Controls.Add($cbDc)

    $lbl3 = New-Object System.Windows.Forms.Label
    $lbl3.Text = "空闲"
    $lbl3.Location = New-Object System.Drawing.Point((P 568), (P 50))
    $lbl3.Size = New-Object System.Drawing.Size((P 40), (P 24))
    $lbl3.ForeColor = $T.Sub
    $lbl3.BackColor = $T.Card
    $card1.Controls.Add($lbl3)

    $num = New-Object System.Windows.Forms.NumericUpDown
    $num.Location = New-Object System.Drawing.Point((P 608), (P 47))
    $num.Size = New-Object System.Drawing.Size((P 62), (P 24))
    $num.Minimum = 0
    $num.Maximum = 240
    $num.Value = [decimal][int]$rules.idle.minutes
    $num.BackColor = $T.Bg
    $num.ForeColor = $T.Text
    $card1.Controls.Add($num)

    $lbl4 = New-Object System.Windows.Forms.Label
    $lbl4.Text = "分钟后切到"
    $lbl4.Location = New-Object System.Drawing.Point((P 674), (P 50))
    $lbl4.Size = New-Object System.Drawing.Size((P 78), (P 24))
    $lbl4.ForeColor = $T.Sub
    $lbl4.BackColor = $T.Card
    $card1.Controls.Add($lbl4)

    $cbIdle = New-Object System.Windows.Forms.ComboBox
    $cbIdle.DropDownStyle = "DropDownList"
    $cbIdle.Location = New-Object System.Drawing.Point((P 748), (P 46))
    $cbIdle.Size = New-Object System.Drawing.Size((P 72), (P 26))
    $cbIdle.Anchor = "Top,Right"
    $cbIdle.FlatStyle = "Flat"
    $cbIdle.BackColor = $T.Bg
    $cbIdle.ForeColor = $T.Text
    foreach ($m in $modes) { [void]$cbIdle.Items.Add($m) }
    $cbIdle.DisplayMember = "Label"
    $card1.Controls.Add($cbIdle)

    $lbl5 = New-Object System.Windows.Forms.Label
    $lbl5.Text = "空闲设为 0 分钟 = 不按空闲切换"
    $lbl5.Location = New-Object System.Drawing.Point((P 16), (P 86))
    $lbl5.Size = New-Object System.Drawing.Size((P 500), (P 20))
    $lbl5.ForeColor = $T.Faint
    $lbl5.Font = $Global:F.Tiny
    $lbl5.BackColor = $T.Card
    $card1.Controls.Add($lbl5)

    # ---- 卡片二：进程触发 ----
    $card2 = New-Object System.Windows.Forms.Panel
    $card2.Location = New-Object System.Drawing.Point((P 24), (P 206))
    $card2.Size = New-Object System.Drawing.Size((P 832), (P 300))
    $card2.BackColor = $T.Card
    $card2.Anchor = "Top,Bottom,Left,Right"
    $form.Controls.Add($card2)

    $lblP = New-Object System.Windows.Forms.Label
    $lblP.Text = "启动这些程序时自动切到指定模式（前台运行即生效，退出后回到插电/电池规则）"
    $lblP.Location = New-Object System.Drawing.Point((P 16), (P 10))
    $lblP.Size = New-Object System.Drawing.Size((P 780), (P 20))
    $lblP.ForeColor = $T.Sub
    $lblP.Font = $Global:F.Tiny
    $lblP.BackColor = $T.Card
    $card2.Controls.Add($lblP)

    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = "Details"
    $lv.FullRowSelect = $true
    $lv.MultiSelect = $false
    $lv.GridLines = $false
    $lv.HeaderStyle = "Nonclickable"
    $lv.BackColor = $T.Bg
    $lv.ForeColor = $T.Text
    $lv.BorderStyle = "None"
    $lv.Font = $Global:F.Sub
    $lv.Location = New-Object System.Drawing.Point((P 16), (P 36))
    $lv.Size = New-Object System.Drawing.Size((P 800), (P 186))
    $lv.Anchor = "Top,Bottom,Left,Right"
    $card2.Controls.Add($lv)
    [void]$lv.Columns.Add("程序（进程名）", (P 480))
    [void]$lv.Columns.Add("切到模式", (P 300))

    $cbProc = New-Object System.Windows.Forms.ComboBox
    $cbProc.Location = New-Object System.Drawing.Point((P 16), (P 234))
    $cbProc.Size = New-Object System.Drawing.Size((P 300), (P 24))
    $cbProc.Anchor = "Bottom,Left"
    $cbProc.FlatStyle = "Flat"
    $cbProc.BackColor = $T.Bg
    $cbProc.ForeColor = $T.Text
    $card2.Controls.Add($cbProc)

    $cbProcMode = New-Object System.Windows.Forms.ComboBox
    $cbProcMode.DropDownStyle = "DropDownList"
    $cbProcMode.Location = New-Object System.Drawing.Point((P 326), (P 234))
    $cbProcMode.Size = New-Object System.Drawing.Size((P 130), (P 24))
    $cbProcMode.Anchor = "Bottom,Left"
    $cbProcMode.FlatStyle = "Flat"
    $cbProcMode.BackColor = $T.Bg
    $cbProcMode.ForeColor = $T.Text
    foreach ($m in $modes) { [void]$cbProcMode.Items.Add($m) }
    $cbProcMode.DisplayMember = "Label"
    $cbProcMode.SelectedIndex = 0
    $card2.Controls.Add($cbProcMode)

    # 运行中的有窗口进程（去重）
    try {
        $names = @{}
        foreach ($p in @(Get-Process -ErrorAction SilentlyContinue)) {
            if ($p.MainWindowHandle -eq [IntPtr]::Zero) { continue }
            if (-not $p.Path) { continue }
            $names[$p.ProcessName.ToLowerInvariant()] = $p.ProcessName + ".exe"
        }
        foreach ($k in ($names.Keys | Sort-Object)) { [void]$cbProc.Items.Add($names[$k]) }
    } catch { }
    if ($cbProc.Items.Count -gt 0) { $cbProc.SelectedIndex = 0 }

    $updCount = { $script:AutoProcCountLabel.Text = "共 " + $lv.Items.Count + " 条进程规则" }
    $btnAdd = New-GhostButton -Parent $card2 -Text "添加" -X (P 466) -Y (P 230) -W (P 80) -H (P 32) -OnClick {
        $exe = ([string]$cbProc.Text).Trim()
        if (-not $exe) {
            Set-Toast "先选或输入一个程序名再添加" "warn"
            return
        }
        $exe = [System.IO.Path]::GetFileName($exe)
        if ($exe -notmatch '\.exe$') { $exe += ".exe" }
        $mode = $cbProcMode.SelectedItem.Key
        $target = $null
        foreach ($it in $lv.Items) {
            if ($it.Text -ieq $exe) { $target = $it; break }
        }
        if ($target) {
            # 只改显示文字不够：保存时读的是 Tag，不更新就会把旧模式写回去
            $target.SubItems[1].Text = (Get-ModeLabel $mode)
            $target.Tag = $mode
            $target.Selected = $true
            $lv.EnsureVisible($target.Index)
            Set-Toast ("已更新 " + $exe + " → " + (Get-ModeLabel $mode)) "info"
        } else {
            $item = New-Object System.Windows.Forms.ListViewItem($exe)
            [void]$item.SubItems.Add((Get-ModeLabel $mode))
            $item.Tag = $mode
            $lv.Items.Add($item) | Out-Null
            $item.Selected = $true
            $lv.EnsureVisible($item.Index)
            Set-Toast ("已添加 " + $exe + " → " + (Get-ModeLabel $mode)) "info"
        }
        & $updCount
        $Global:AutoFormDirty = $true
    }
    $btnAdd.Anchor = "Bottom,Left"

    $btnDel = New-GhostButton -Parent $card2 -Text "删除选中" -X (P 554) -Y (P 230) -W (P 96) -H (P 32) -OnClick {
        if ($lv.SelectedItems.Count -gt 0) {
            $name = [string]$lv.SelectedItems[0].Text
            $lv.Items.Remove($lv.SelectedItems[0])
            & $updCount
            $Global:AutoFormDirty = $true
            Set-Toast ("已删除 " + $name + "（点「保存规则」后生效）") "info"
        } else {
            Set-Toast "先选中一行再删除" "warn"
        }
    }
    $btnDel.Anchor = "Bottom,Left"

    $lblCount = New-Object System.Windows.Forms.Label
    $lblCount.Location = New-Object System.Drawing.Point((P 660), (P 236))
    $lblCount.Size = New-Object System.Drawing.Size((P 156), (P 22))
    $lblCount.ForeColor = $T.Faint
    $lblCount.Font = $Global:F.Tiny
    $lblCount.BackColor = $T.Card
    $lblCount.Anchor = "Bottom,Left"
    $card2.Controls.Add($lblCount)
    $script:AutoProcCountLabel = $lblCount
    $Global:AutoFormDirty = $false

    # ---- 初始化下拉选中 ----
    $pick = { param($cb, $key) for ($i = 0; $i -lt $cb.Items.Count; $i++) { if ($cb.Items[$i].Key -eq $key) { $cb.SelectedIndex = $i; return } } $cb.SelectedIndex = 0 }
    & $pick $cbAc ([string]$rules.powerLine.ac)
    & $pick $cbDc ([string]$rules.powerLine.dc)
    & $pick $cbIdle ([string]$rules.idle.mode)

    foreach ($p in @($rules.processes)) {
        if (-not $p) { continue }
        $item = New-Object System.Windows.Forms.ListViewItem([string]$p.exe)
        [void]$item.SubItems.Add((Get-ModeLabel ([string]$p.mode)))
        $item.Tag = [string]$p.mode
        $lv.Items.Add($item) | Out-Null
    }
    & $updCount
    # 双击行 = 把该行填回上方编辑框改模式；Del 删选中、Enter 在程序框里直接添加
    $lv.Add_DoubleClick({
        if ($lv.SelectedItems.Count -gt 0) {
            $it = $lv.SelectedItems[0]
            $cbProc.Text = [string]$it.Text
            for ($i = 0; $i -lt $cbProcMode.Items.Count; $i++) {
                if ($cbProcMode.Items[$i].Key -eq [string]$it.Tag) { $cbProcMode.SelectedIndex = $i; break }
            }
            $cbProc.Focus()
        }
    })
    $lv.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Delete -and $s.SelectedItems.Count -gt 0) {
            $s.Items.Remove($s.SelectedItems[0])
            & $updCount
            $Global:AutoFormDirty = $true
        }
    })
    $cbProc.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Enter) { $btnAdd.PerformClick() }
    })

    # ---- 底栏 ----
    $barY = 528
    $btnSave = New-GhostButton -Parent $form -Text "保存规则" -X (P 24) -Y (P $barY) -W (P 110) -H (P 36) -OnClick {
        $obj = [PSCustomObject]@{
            version       = 1
            enabled       = [bool]$chk.Checked
            powerLine     = [PSCustomObject]@{ ac = $cbAc.SelectedItem.Key; dc = $cbDc.SelectedItem.Key }
            processes     = @()
            idle          = [PSCustomObject]@{ minutes = [int]$num.Value; mode = $cbIdle.SelectedItem.Key }
        }
        $arr = @()
        foreach ($it in $lv.Items) {
            $arr += [PSCustomObject]@{ exe = $it.Text; mode = [string]$it.Tag }
        }
        $obj.processes = $arr
        if (Save-AutoRules -Rules $obj) { Set-Toast "自动切换规则已保存（后台守护会在 3 秒内读到）" "ok"; $Global:AutoFormDirty = $false }
        else { Set-Toast "保存失败，详见日志" "warn" }
    }

    $lblDaemon = New-Object System.Windows.Forms.Label
    $lblDaemon.Location = New-Object System.Drawing.Point((P 146), (P 536))
    $lblDaemon.Size = New-Object System.Drawing.Size((P 150), (P 24))
    $lblDaemon.ForeColor = $T.Faint
    $lblDaemon.Font = $Global:F.Tiny
    $lblDaemon.BackColor = $T.Bg
    $form.Controls.Add($lblDaemon)

    $refreshDaemon = {
        if (Test-AutoDaemonRunning) { $lblDaemon.Text = "后台守护：运行中"; $lblDaemon.ForeColor = $Global:T.Saver }
        else { $lblDaemon.Text = "后台守护：未运行"; $lblDaemon.ForeColor = $Global:T.Faint }
    }
    & $refreshDaemon

    New-GhostButton -Parent $form -Text "启动守护" -X (P 300) -Y (P $barY) -W (P 110) -H (P 36) -OnClick {
        if (Start-AutoDaemon) { Set-Toast "后台守护已启动" "ok" } else { Set-Toast "启动失败，详见日志" "warn" }
        & $refreshDaemon
    } | Out-Null

    New-GhostButton -Parent $form -Text "停止守护" -X (P 418) -Y (P $barY) -W (P 110) -H (P 36) -OnClick {
        if (Stop-AutoDaemon) { Set-Toast "后台守护已停止" "ok" } else { Set-Toast "停止超时（可稍后再试）" "warn" }
        & $refreshDaemon
    } | Out-Null

    $chkStartup = New-Object System.Windows.Forms.CheckBox
    $chkStartup.Text = "开机自动启动守护"
    $chkStartup.Location = New-Object System.Drawing.Point((P 540), (P 536))
    $chkStartup.Size = New-Object System.Drawing.Size((P 170), (P 24))
    $chkStartup.ForeColor = $T.Sub
    $chkStartup.BackColor = $T.Bg
    $chkStartup.Font = $Global:F.Tiny
    $chkStartup.Checked = Test-AutoStartupEnabled
    $chkStartup.Add_Click({
        $ok = Set-AutoStartup -Enable $chkStartup.Checked
        if (-not $ok) {
            $chkStartup.Checked = -not $chkStartup.Checked
            Set-Toast "设置开机启动失败" "warn"
        } else {
            Set-Toast $(if ($chkStartup.Checked) { "已加入开机启动" } else { "已移出开机启动" }) "ok"
        }
    })
    $form.Controls.Add($chkStartup)

    New-GhostButton -Parent $form -Text "关闭" -X (P 756) -Y (P $barY) -W (P 100) -H (P 36) -OnClick {
        $form.Close()
    } | Out-Null

    # 守护状态 2 秒轮询（窗口开着时状态不僵）；关窗未保存先确认
    $daemonTimer = New-Object System.Windows.Forms.Timer
    $daemonTimer.Interval = 2000
    $daemonTimer.Add_Tick({ & $refreshDaemon })
    $daemonTimer.Start()
    $form.Add_FormClosing({
        param($s, $e)
        $daemonTimer.Stop()
        $daemonTimer.Dispose()
        if ($Global:AutoFormDirty) {
            $r = Show-Confirm -Title "未保存的修改" -Message "自动切换规则还有未保存的修改（关掉窗口就丢了；注意「启动守护/开机自启」是立即生效的）。`r`n`r`n确定不保存直接关窗吗？" -Buttons @("不保存，关窗","先不关")
            if ($r -ne "不保存，关窗") { $e.Cancel = $true; return }
        }
    })
    $form.Add_Shown({
        try {
            Set-TitleBarTheme -Form $this -Dark $Global:T.DarkTitle
            Set-WindowRounded -Form $this
        } catch { }
    })
    [void]$form.ShowDialog()
    $script:AutoProcCountLabel = $null
    $Global:AutoFormDirty = $false
}
