function Show-Main {
    $T = $Global:T
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "电源控制台"
    # 可缩放：用户可拖边框调整大小。内容区保持固定宽度并水平居中，
    # 页眉/页脚随窗口拉伸 —— 这样不需重排几十个绝对定位的控件，风险最低。
    $form.FormBorderStyle = "Sizable"
    $form.MaximizeBox = $true
    $form.MinimizeBox = $true
    $form.StartPosition = "Manual"
    $form.BackColor = $T.Bg
    $form.ForeColor = $T.Text
    $form.Font = $Global:F.Sub
    $form.AutoScaleMode = "None"
    $form.KeyPreview = $true
    Enable-DoubleBuffer -Control $form
    $Global:UI.form = $form
    $Global:UI.modeRows = @()
    $Global:UI.themeControls = New-Object System.Collections.ArrayList
    $Global:UI.toastKind = "info"

    # ---------- 布局参数（设计稿单位，96dpi） ----------
    $W        = 520          # 内容宽度
    $PAD      = 28           # 左右边距
    $CW       = $W - $PAD * 2
    $HEAD_H   = 74           # 页眉高
    $FOOT_H   = 52           # 页脚高
    $BODY_PAD = 16           # 内容区上下内边距
    # 内容区所需高度（不含页眉页脚）。实际值在控件排布完成后由 $y 重算，
    # 这里给一个略大的初值，确保首帧不会先压缩再撑开
    $BODY_H   = 910

    # ---------- 窗口高度自适应：屏幕放不下时压缩，放得下就完整显示 ----------
    # 工作区取"记忆位置所在的那块屏"，没有记忆时退回主屏。
    # 只认主屏会让放在副屏上的窗口用主屏的尺寸上限判断，双屏时被强行拉回主屏。
    $wa = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    try {
        $px = [int]$Global:Config.X; $py = [int]$Global:Config.Y
        if ($px -ne 0 -or $py -ne 0) {
            $scr = [System.Windows.Forms.Screen]::FromPoint((New-Object System.Drawing.Point($px, $py)))
            if ($scr) { $wa = $scr.WorkingArea }
        }
    } catch { }
    $availH = [int](($wa.Height - 24) / $Global:S)       # 换算回设计稿单位
    $winH = [Math]::Min($HEAD_H + $BODY_H + $FOOT_H, $availH)
    $winH = [Math]::Max($winH, 460)                      # 极端情况下保底
    $form.ClientSize = New-Object System.Drawing.Size((P $W), (P $winH))
    # 最小尺寸：宽度不能窄于内容（否则右侧被裁），高度保底能看全页眉页脚
    $form.MinimumSize = New-Object System.Drawing.Size((P $W), (P 460))

    # ---------- 页眉（固定高度，宽度随窗口拉伸） ----------
    $header = New-Object System.Windows.Forms.Panel
    $header.Location = New-Object System.Drawing.Point(0, 0)
    $header.Size = New-Object System.Drawing.Size((P $W), (P $HEAD_H))
    $header.BackColor = $T.Header
    $header.Anchor = "Top,Left,Right"
    Enable-DoubleBuffer -Control $header
    Register-ThemeControl -Control $header -Role "header"
    $header.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T2 = $Global:T
        $g.SmoothingMode = "AntiAlias"
        # 底部细分隔线
        $pen = New-Object System.Drawing.Pen($T2.Divider, [float](P 1))
        $g.DrawLine($pen, 0, ($s.Height - 1), $s.Width, ($s.Height - 1))
        $pen.Dispose()
    })
    $form.Controls.Add($header)
    $Global:UI.header = $header

    $title = New-Object System.Windows.Forms.Label
    $title.Text = "电源控制台"
    $title.Location = New-Object System.Drawing.Point((P $PAD), (P 14))
    $title.Size = New-Object System.Drawing.Size((P 260), (P 32))
    $title.ForeColor = $T.Text
    $title.Font = $Global:F.Title
    $title.BackColor = $T.Header
    Register-ThemeControl -Control $title -Role "header" -Fg "text"
    $header.Controls.Add($title)

    $sub = New-Object System.Windows.Forms.Label
    $sub.Text = "一键切换电源与显卡策略"
    $sub.Location = New-Object System.Drawing.Point((P $PAD + 2), (P 48))
    $sub.Size = New-Object System.Drawing.Size((P 330), (P 20))
    $sub.ForeColor = $T.Sub
    $sub.Font = $Global:F.Sub
    $sub.BackColor = $T.Header
    Register-ThemeControl -Control $sub -Role "header" -Fg "sub"
    $header.Controls.Add($sub)

    $sw = New-ThemeSwitch -Parent $header -X (P ($W - $PAD - 96)) -Y (P 20) -W (P 96) -H (P 32) -OnClick {
        $next = if ($Global:ThemeName -eq "light") { "dark" } else { "light" }
        Apply-ThemeLive -Form $Global:UI.form -ThemeName $next
    }
    $sw.Anchor = "Top,Right"      # 固定在页眉右上角，窗口变宽时跟着走
    $Global:UI.themeSwitch = $sw

    # ---------- 内容区（可滚动） ----------
    $body = New-Object System.Windows.Forms.Panel
    $body.Location = New-Object System.Drawing.Point(0, (P $HEAD_H))
    $body.Size = New-Object System.Drawing.Size((P $W), (P ($winH - $HEAD_H - $FOOT_H)))
    $body.BackColor = $T.Bg
    $body.AutoScroll = $true
    $body.Anchor = "Top,Bottom,Left,Right"
    Register-ThemeControl -Control $body -Role "bg"
    $form.Controls.Add($body)
    $Global:UI.body = $body

    # content 宽度必须明显小于 body，否则 AutoScroll 会因"刚好等宽"判定横向溢出而出现横向滚动条
    $content = New-Object System.Windows.Forms.Panel
    $content.Location = New-Object System.Drawing.Point(0, 0)
    $content.Size = New-Object System.Drawing.Size((P ($W - 20)), (P $BODY_H))
    $content.BackColor = $T.Bg
    Register-ThemeControl -Control $content -Role "bg"
    $body.Controls.Add($content)
    $Global:UI.content = $content

    $y = $BODY_PAD

    # ---------- 状态卡片 ----------
    $card = New-StatusCard -Parent $content -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 112)
    $Global:UI.statusCard = $card
    Register-ThemeControl -Control $card -Role "bg"

    $lblMode = New-Object System.Windows.Forms.Label
    $lblMode.Text = "—"
    $lblMode.Location = New-Object System.Drawing.Point((P 16), (P 12))
    $lblMode.Size = New-Object System.Drawing.Size((P 340), (P 30))
    $lblMode.ForeColor = $T.Text
    $lblMode.Font = $Global:F.H1
    $lblMode.BackColor = $T.Card
    Register-ThemeControl -Control $lblMode -Role "card" -Fg "text"
    $card.Controls.Add($lblMode)
    $Global:UI.lblMode = $lblMode

    $lblMeta = New-Object System.Windows.Forms.Label
    $lblMeta.Text = ""
    $lblMeta.Location = New-Object System.Drawing.Point((P 16), (P 46))
    $lblMeta.Size = New-Object System.Drawing.Size((P 400), (P 18))
    $lblMeta.ForeColor = $T.Sub
    $lblMeta.Font = $Global:F.Tiny
    $lblMeta.BackColor = $T.Card
    Register-ThemeControl -Control $lblMeta -Role "card" -Fg "sub"
    $card.Controls.Add($lblMeta)
    $Global:UI.lblMeta = $lblMeta

    $lblGpu = New-Object System.Windows.Forms.Label
    $lblGpu.Text = ""
    $lblGpu.Location = New-Object System.Drawing.Point((P 16), (P 64))
    $lblGpu.Size = New-Object System.Drawing.Size((P 404), (P 36))
    $lblGpu.ForeColor = $T.Faint
    $lblGpu.Font = $Global:F.Tiny
    $lblGpu.BackColor = $T.Card
    Register-ThemeControl -Control $lblGpu -Role "card" -Fg "faint"
    $card.Controls.Add($lblGpu)
    $Global:UI.lblGpu = $lblGpu

    $Global:UI.tip = New-Object System.Windows.Forms.ToolTip
    $Global:UI.tip.AutoPopDelay = 20000

    $y += 112 + 8

    # ---------- 权限提示条（非管理员时出现） ----------
    if (-not $Global:IsAdmin) {
        $warn = New-Object System.Windows.Forms.Panel
        $warn.Location = New-Object System.Drawing.Point((P $PAD), (P $y))
        $warn.Size = New-Object System.Drawing.Size((P $CW), (P 34))
        $warn.BackColor = $T.Bg
        Enable-DoubleBuffer -Control $warn
        Register-ThemeControl -Control $warn -Role "bg"
        $warn.Add_Paint({
            param($s, $e)
            $g = $e.Graphics
            $T2 = $Global:T
            $g.SmoothingMode = "AntiAlias"
            $g.TextRenderingHint = "ClearTypeGridFit"
            $cw = $s.Width - (P 2); $ch = $s.Height - (P 4)
            $path = New-RoundPath (P 1) (P 1) $cw $ch (P 9)
            $b = New-Object System.Drawing.SolidBrush (WithAlpha $T2.Warn 22)
            $g.FillPath($b, $path); $b.Dispose()
            $pen = New-Object System.Drawing.Pen((WithAlpha $T2.Warn 90), [float](P 1))
            $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
            [System.Windows.Forms.TextRenderer]::DrawText($g, "⚠ 标准用户即可正常切换，无需提权运行",
                $Global:F.Tiny, (New-Object System.Drawing.Rectangle (P 12), (P 1), ($cw - (P 24)), $ch), $T2.Warn, $TF_VCENTER)
        })
        $content.Controls.Add($warn)
        $y += 34 + 8
    }

    # ---------- 场景模式 ----------
    New-SectionHeader -Parent $content -Text "场景模式" -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 22) -Accent $T.AI | Out-Null
    $y += 24

    $Global:UI.modeRows += New-ModeRow -Parent $content -Icon "gamepad" -Title (Get-ModeLabel "game") -Sub ([string]$Global:ModeCfg["game"].desc) `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 72) -Accent $T.Game -ModeKey "game" -OnClick {
        $fail = Apply-Mode "game"
        Refresh-Status
        if ($fail -gt 0) { Set-Toast ((Get-ModeLabel "game") + "切换失败：" + $fail + " 项未生效，详见日志") "warn" }
        else { Set-Toast ("已切换到" + (Get-ModeLabel "game") + " · " + (Get-Date -Format "HH:mm:ss")) "ok" }
    }
    $y += 72 + 6

    $Global:UI.modeRows += New-ModeRow -Parent $content -Icon "bolt" -Title (Get-ModeLabel "ai") -Sub ([string]$Global:ModeCfg["ai"].desc) `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 72) -Accent $T.AI -ModeKey "ai" -OnClick {
        $fail = Apply-Mode "ai"
        Refresh-Status
        if ($fail -gt 0) { Set-Toast ((Get-ModeLabel "ai") + "切换失败：" + $fail + " 项未生效，详见日志") "warn" }
        else { Set-Toast ("已切换到" + (Get-ModeLabel "ai") + " · " + (Get-Date -Format "HH:mm:ss")) "ok" }
    }
    $y += 72 + 6

    $Global:UI.modeRows += New-ModeRow -Parent $content -Icon "battery" -Title (Get-ModeLabel "saver") -Sub ([string]$Global:ModeCfg["saver"].desc) `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 72) -Accent $T.Saver -ModeKey "saver" -OnClick {
        $r = [System.Windows.Forms.MessageBox]::Show(
            "省电模式包含两件事：`r`n`r`n1）切换到省电电源方案（插电与电池均生效：限制 CPU 上限、快速息屏、网卡省电）`r`n2）把当前运行的程序全部设为优先使用集成显卡（会覆盖已单独设过的偏好，之后可一键还原）`r`n`r`n【是】两件都做　　【否】只切电源方案　　【取消】什么都不做",
            "切换到省电模式",
            [System.Windows.Forms.MessageBoxButtons]::YesNoCancel,
            [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($r -eq [System.Windows.Forms.DialogResult]::Cancel) { return }
        $fail = Apply-Mode "saver"
        $n = 0
        if ($r -eq [System.Windows.Forms.DialogResult]::Yes) { $n = Set-AllRunningGpuPreference -Preference 1 }
        Refresh-Status
        $msg = if ($fail -gt 0) {
            (Get-ModeLabel "saver") + "切换失败：" + $fail + " 项未生效，详见日志"
        } else {
            "已切换到" + (Get-ModeLabel "saver") + " · " + (Get-Date -Format "HH:mm:ss")
        }
        if ($n -gt 0) { $msg += " · " + $n + " 个程序已设集显" }
        if ($fail -gt 0) { Set-Toast $msg "warn" }
        else { Set-Toast $msg "ok" }
    }
    $y += 72 + 6

    New-ActionRow -Parent $content -Icon "refresh" -Text "恢复平衡模式（系统默认方案）" -Right "重置" `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 42) -Accent $T.Neutral -OnClick {
        $fail = Apply-Mode "balanced"
        Refresh-Status
        if ($fail -gt 0) { Set-Toast ("恢复平衡模式失败：" + $fail + " 项未生效，详见日志") "warn" }
        else { Set-Toast ("已恢复平衡模式 · " + (Get-Date -Format "HH:mm:ss")) "ok" }
    } | Out-Null
    $y += 42 + 14

    # ---------- 进程管理 ----------
    New-SectionHeader -Parent $content -Text "进程管理" -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 22) -Accent $T.AI | Out-Null
    $y += 24

    $procRuleCount = @((Load-ProcessRules).items).Count
    $procRight = if ($procRuleCount -gt 0) { "" + $procRuleCount + " 条规则" } else { "未设置" }
    New-ActionRow -Parent $content -Icon "gauge" -Text "管理进程优先级与核心分配（逐个设置）" -Right $procRight `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 42) -Accent $T.AI -OnClick {
        Show-ProcessManager
    } | Out-Null
    $y += 42 + 6

    $autoRules = Load-AutoRules
    $autoRunning = Test-AutoDaemonRunning
    $autoRight = if (-not $autoRules.enabled) { "未启用" } elseif ($autoRunning) { "运行中" } else { "守护未启动" }
    New-ActionRow -Parent $content -Icon "refresh" -Text "自动切换（插电 / 电池 / 指定程序 / 空闲）" -Right $autoRight `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 42) -Accent $T.Teal -OnClick {
        Show-AutoSwitcher
        Refresh-Status
    } | Out-Null
    $y += 42 + 14

    # ---------- 显卡管理 ----------
    New-SectionHeader -Parent $content -Text "显卡管理" -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 22) -Accent $T.Gold | Out-Null
    $y += 24

    New-ActionRow -Parent $content -Icon "chip" -Text "管理应用显卡分配（逐个设置）" -Right "逐项" `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 42) -Accent $T.Gold -OnClick {
        Show-GpuManager
    } | Out-Null
    $y += 42 + 6

    New-ActionRow -Parent $content -Icon "gauge" -Text "查看显卡占用（哪些在走独显）" -Right "实时" `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 42) -Accent $T.Teal -OnClick {
        Show-GpuUsage
    } | Out-Null
    $y += 42 + 6

    $info = Get-GpuBackupInfo
    $hasBackup = [bool]$info
    $rightText = if ($hasBackup) { "可还原" } else { "无备份" }
    $Global:UI.btnRestoreGpu = New-ActionRow -Parent $content -Icon "history" -Text "还原上次显卡设置（一键回退）" -Right $rightText `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 42) -Accent $T.Gold -IsEnabled $hasBackup -OnClick {
        $obj = Get-GpuBackupInfo
        if (-not $obj) {
            [void][System.Windows.Forms.MessageBox]::Show("还没有可还原的备份。`r`n只有执行过「省电模式 + 切集显」或批量设置后才会生成备份。", "提示")
            return
        }
        $r = [System.Windows.Forms.MessageBox]::Show(
            "将按 " + $obj.SavedAt + " 的备份还原 " + @($obj.Items).Count + " 个程序的显卡偏好。`r`n`r`n还原后备份文件会被清除，下次批量设置时会重新记录原始值。`r`n`r`n确定继续吗？",
            "还原显卡设置", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
        if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        $n = Restore-GpuBackup
        Clear-GpuBackup | Out-Null
        $Global:UI.btnRestoreGpu.Tag.On = $false
        $Global:UI.btnRestoreGpu.Tag.Right = "无备份"
        $Global:UI.btnRestoreGpu.Invalidate()
        Refresh-Status
        Set-Toast ("已按备份还原 " + $n + " 个程序的显卡偏好") "ok"
    }
    $Global:UI.backupTime = if ($hasBackup) { $info.SavedAt } else { "" }
    $y += 42 + 14

    # ---------- 系统工具 ----------
    New-SectionHeader -Parent $content -Text "系统工具" -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 22) -Accent $T.Purple | Out-Null
    $y += 24

    $storageOn = Get-StorageSenseState
    $storageRight = if ($storageOn) { "已开启" } else { "未开启" }
    $Global:UI.btnStorage = New-ActionRow -Parent $content -Icon "broom" -Text "自动清理（临时文件 + 回收站 30 天）" -Right $storageRight `
        -X (P $PAD) -Y (P $y) -W (P $CW) -H (P 42) -Accent $T.Purple -OnClick {
        $nowOn = Get-StorageSenseState
        if ($nowOn) {
            $r = [System.Windows.Forms.MessageBox]::Show(
                "存储感知当前已开启。`r`n`r`n关闭后系统将不再自动清理临时文件与回收站。`r`n`r`n确定关闭吗？",
                "关闭自动清理", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Question)
            if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
            if (Disable-StorageSense) {
                $Global:UI.btnStorage.Tag.Right = "未开启"
                $Global:UI.btnStorage.Invalidate()
                Set-Toast ("存储感知已关闭 · " + (Get-Date -Format "HH:mm:ss")) "ok"
            } else { Set-Toast "关闭存储感知失败，详见日志" "warn" }
            return
        }
        $r = [System.Windows.Forms.MessageBox]::Show(
            "开启后系统会自动执行以下清理：`r`n`r`n· 临时文件`r`n· 回收站中超过 30 天的文件（删除后无法恢复）`r`n`r`n下载文件夹不会被清理。`r`n`r`n确定开启吗？",
            "开启自动清理", [System.Windows.Forms.MessageBoxButtons]::YesNo, [System.Windows.Forms.MessageBoxIcon]::Warning)
        if ($r -ne [System.Windows.Forms.DialogResult]::Yes) { return }
        if (Enable-StorageSense) {
            $Global:UI.btnStorage.Tag.Right = "已开启"
            $Global:UI.btnStorage.Invalidate()
            Set-Toast ("存储感知已开启 · 临时文件 + 回收站(30天) · " + (Get-Date -Format "HH:mm:ss")) "ok"
        } else { Set-Toast "存储感知设置失败，详见日志" "warn" }
    }
    $y += 42 + 10

    New-GhostButton -Parent $content -Text "操作日志" -X (P $PAD) -Y (P $y) -W (P ([int]($CW / 2) - 4)) -H (P 36) -OnClick {
        Show-LogWindow
    } | Out-Null
    New-GhostButton -Parent $content -Text "关闭" -X (P ($PAD + [int]($CW / 2) + 4)) -Y (P $y) -W (P ([int]($CW / 2) - 4)) -H (P 36) -OnClick {
        $Global:UI.form.Close()
    } | Out-Null
    $y += 36 + $BODY_PAD

    # 按实际内容重算 content 高度，避免权限条有无导致留白/截断
    $content.Size = New-Object System.Drawing.Size((P ($W - 20)), (P $y))

    # ---------- 页脚状态条（固定高度，贴底且宽度随窗口拉伸） ----------
    $footer = New-Object System.Windows.Forms.Panel
    $footer.Location = New-Object System.Drawing.Point(0, (P ($winH - $FOOT_H)))
    $footer.Size = New-Object System.Drawing.Size((P $W), (P $FOOT_H))
    $footer.BackColor = $T.Header
    $footer.Anchor = "Bottom,Left,Right"
    Enable-DoubleBuffer -Control $footer
    Register-ThemeControl -Control $footer -Role "header"
    $footer.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T2 = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        # 顶部分隔线
        $pen = New-Object System.Drawing.Pen($T2.Divider, [float](P 1))
        $g.DrawLine($pen, 0, 0, $s.Width, 0)
        $pen.Dispose()
        # 状态圆点：ok=绿 / warn=橙 / info=灰
        $dotColor = switch ($Global:UI.toastKind) {
            "ok"   { $T2.Saver }
            "warn" { $T2.Warn }
            default { $T2.Faint }
        }
        $r = P 4
        $cy = [int]($s.Height / 2)
        $b = New-Object System.Drawing.SolidBrush($dotColor)
        $g.FillEllipse($b, (P $PAD), ($cy - $r), ($r * 2), ($r * 2)); $b.Dispose()
        $txt = if ($Global:UI.lblSub) { $Global:UI.lblSub.Text } else { "" }
        [System.Windows.Forms.TextRenderer]::DrawText($g, $txt, $Global:F.Tiny,
            (New-Object System.Drawing.Rectangle (P ($PAD + 14)), 0, ($s.Width - (P ($PAD * 2 + 14))), $s.Height), $T2.Sub, $TF_VCENTER)
    })
    $form.Controls.Add($footer)
    $Global:UI.footer = $footer

    # ---------- 按实际内容高度收口窗口 ----------
    # $BODY_H 只是排布前的初值，真正高度是 $y。这里按 $y 重算一次：
    # 屏幕放得下就刚好贴合内容（不出现多余滚动），放不下才压缩并出滚动条。
    $needH = $HEAD_H + $y + $FOOT_H
    $winH2 = [Math]::Max([Math]::Min($needH, $availH), 460)
    if ($winH2 -ne $winH) {
        $winH = $winH2
        $form.ClientSize = New-Object System.Drawing.Size((P $W), (P $winH))
        $body.Size   = New-Object System.Drawing.Size((P $W), (P ($winH - $HEAD_H - $FOOT_H)))
        $footer.Location = New-Object System.Drawing.Point(0, (P ($winH - $FOOT_H)))
    }
    # content 与 body 高度恰好相等时 AutoScroll 仍可能误判溢出，给 2px 余量避免出现空滚动条
    if (($winH - $HEAD_H - $FOOT_H) -ge $y) {
        $content.Size = New-Object System.Drawing.Size((P ($W - 20)), (P ($y + 2)))
    }
    $Global:UI.bodyH = $y
    $Global:UI.contentW = $W - 20

    # ---------- 窗口缩放时：内容区保持设计宽度并水平居中 ----------
    # 控件全是绝对定位的固定宽度，窗口拉宽后若不居中会左偏很难看；
    # 拉窄时由 MinimumSize 兜住（内容不会小于 $W）。
    $form.Add_Resize({
        try {
            $c = $Global:UI.content
            if (-not $c) { return }
            $bw = $Global:UI.body.ClientSize.Width
            $cw = P $Global:UI.contentW
            $c.Location = New-Object System.Drawing.Point([Math]::Max(0, [int](($bw - $cw) / 2)), 0)
        } catch { }
    })

    # 隐藏的 Label 承载 toast 文本（保持 Set-Toast 逻辑不变）
    $lblSub = New-Object System.Windows.Forms.Label
    $lblSub.Text = "就绪 · 选择一个模式开始"
    $lblSub.Visible = $false
    $lblSub.Size = New-Object System.Drawing.Size(10, 10)
    $form.Controls.Add($lblSub)
    $Global:UI.lblSub = $lblSub

    # ---------- 事件 ----------
    $form.Add_Shown({
        try {
            Set-TitleBarTheme -Form $this -Dark $Global:T.DarkTitle
            Set-WindowRounded -Form $this
        } catch { }
        try {
            Refresh-Status
        } catch {
            Write-Log ("刷新状态失败: " + $_.Exception.Message)
        }
    })

    # Esc 关闭
    $form.Add_KeyDown({
        param($s, $e)
        if ($e.KeyCode -eq [System.Windows.Forms.Keys]::Escape) { $s.Close() }
    })

    # 关闭时记住窗口位置与尺寸（尺寸按设计稿单位存，换 DPI 也不出错）
    $form.Add_FormClosing({
        try {
            $Global:Config.X = $this.Location.X
            $Global:Config.Y = $this.Location.Y
            $Global:Config.W = [int][Math]::Round($this.ClientSize.Width / $Global:S)
            $Global:Config.H = [int][Math]::Round($this.ClientSize.Height / $Global:S)
            Save-Config $Global:Config
        } catch { }
        try { Stop-GpuUsageAsync } catch { }
    })

    # ---------- 窗口尺寸与位置：先恢复尺寸，再按"最终尺寸"校验位置 ----------
    # 顺序很关键：原实现用改尺寸前的矩形判断越界，记忆尺寸套上后窗口可能超出
    # 工作区底部，最后几行按钮被任务栏压住。
    $form.StartPosition = "Manual"
    try {
        $rw = [int]$Global:Config.W; $rh = [int]$Global:Config.H
        if ($rw -gt $W -and $rh -gt 460) {
            $maxW = [int]($wa.Width / $Global:S) - 8
            $maxH = [int]($wa.Height / $Global:S) - 24
            $nw = [Math]::Min($rw, $maxW); $nh = [Math]::Min($rh, $maxH)
            if ($nw -gt $W -and $nh -gt 460) {
                $form.ClientSize = New-Object System.Drawing.Size((P $nw), (P $nh))
                $posNote = "记忆尺寸"
            }
        }
    } catch { }
    $posNote = [string]$posNote

    $sx = [int]$Global:Config.X; $sy = [int]$Global:Config.Y
    $inBounds = ($sx -ge $wa.X) -and ($sy -ge $wa.Y) -and
                (($sx + $form.Width) -le ($wa.X + $wa.Width)) -and
                (($sy + $form.Height) -le ($wa.Y + $wa.Height))
    if ($inBounds -and ($sx -ne 0 -or $sy -ne 0)) {
        $form.Location = New-Object System.Drawing.Point($sx, $sy)
        $posNote = if ($posNote) { "记忆位置+" + $posNote } else { "记忆位置" }
    } else {
        # 用窗口外框（含标题栏）尺寸居中，再夹到工作区内：
        # 窗口比工作区还高时（高 DPI 缩放 / 小屏）直接居中会算出负的 Y，标题栏跑到屏幕外
        # （日志里出现过 Y=-8 / Y=-20）。
        $cx = [int]($wa.X + ($wa.Width - $form.Width) / 2)
        $cy = [int]($wa.Y + ($wa.Height - $form.Height) / 2)
        $cx = [Math]::Max($wa.X, [Math]::Min($cx, $wa.X + $wa.Width - $form.Width))
        $cy = [Math]::Max($wa.Y, [Math]::Min($cy, $wa.Y + $wa.Height - $form.Height))
        $form.Location = New-Object System.Drawing.Point($cx, $cy)
        $posNote = if ($posNote) { "居中+" + $posNote } else { "居中" }
    }
    Write-Log ("控制台已启动（" + $Global:ThemeName + " 主题） 位置=" + $form.Location.ToString() + "(" + $posNote + ") 尺寸=" + $form.Width + "x" + $form.Height + " 缩放=" + $Global:S)
    [void]$form.ShowDialog()
    $Global:UI.form = $null
}