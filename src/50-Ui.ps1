function New-SectionHeader {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H, $Accent)
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.BackColor = $Global:T.Bg
    Enable-DoubleBuffer -Control $p
    $p.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        $dot = New-RoundPath (P 1) (P 7) (P 7) (P 7) (P 3.5)
        $b = New-Object System.Drawing.SolidBrush($s.Tag.Accent)
        $g.FillPath($b, $dot); $b.Dispose(); $dot.Dispose()
        $tx = P 16
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Tag.Text, $Global:F.Tiny, (New-Object System.Drawing.Rectangle ($tx), (P 1), (P 200), (P 18)), $Global:T.Sub, $TF_LEFT)
        $tw = [System.Windows.Forms.TextRenderer]::MeasureText($s.Tag.Text, $Global:F.Tiny).Width
        $lineX = $tx + $tw + (P 10)
        $pen = New-Object System.Drawing.Pen($Global:T.Border, [float](P 1))
        $g.DrawLine($pen, $lineX, (P 9), ($s.Width - (P 2)), (P 9))
        $pen.Dispose()
    })
    $p.Tag = [PSCustomObject]@{ Text = $Text; Accent = $Accent }
    $Parent.Controls.Add($p)
    Register-ThemeControl -Control $p -Role "bg"
}

function New-ModeRow {
    param($Parent, [string]$Icon, [string]$Title, [string]$Sub, [int]$X, [int]$Y, [int]$W, [int]$H,
          $Accent, [string]$ModeKey, [scriptblock]$OnClick)
    $btn = New-Object System.Windows.Forms.Button
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.FlatAppearance.MouseOverBackColor = $Global:T.Bg
    $btn.FlatAppearance.MouseDownBackColor = $Global:T.Bg
    $btn.Location = New-Object System.Drawing.Point($X, $Y)
    $btn.Size = New-Object System.Drawing.Size($W, $H)
    $btn.BackColor = $Global:T.Bg
    $btn.Text = ""
    $btn.TabStop = $false
    $btn.Cursor = "Hand"
    Enable-DoubleBuffer -Control $btn
    $btn.Tag = [PSCustomObject]@{ State = "normal"; Icon = $Icon; Title = $Title; Sub = $Sub; Accent = $Accent; Mode = $ModeKey }

    $btn.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        $st = $s.Tag.State
        $cw = $s.Width - (P 4)
        $ch = $s.Height - (P 8)
        $cx = P 2; $cy = P 1
        for ($i = 3; $i -ge 1; $i--) {
            $sp = New-RoundPath $cx ($cy + ($i * $Global:S)) $cw $ch (P 14)
            $sb = New-Object System.Drawing.SolidBrush (WithAlpha $T.Shadow 8)
            $g.FillPath($sb, $sp); $sb.Dispose(); $sp.Dispose()
        }
        $active = ($Global:UI.currentMode -eq $s.Tag.Mode)
        $fill = $T.Card
        if ($st -eq "hover") { $fill = MixColor $T.Card $s.Tag.Accent 0.06 }
        if ($st -eq "pressed") { $fill = MixColor $T.Card $s.Tag.Accent 0.11 }
        $path = New-RoundPath $cx $cy $cw $ch (P 14)
        $b = New-Object System.Drawing.SolidBrush($fill)
        $g.FillPath($b, $path); $b.Dispose()
        if ($active) { $bc = WithAlpha $s.Tag.Accent 140 }
        elseif ($st -ne "normal") { $bc = WithAlpha $s.Tag.Accent 95 }
        else { $bc = $T.Border }
        $pw = [float](($(if ($active) { 1.8 } else { 1.0 })) * $Global:S)
        $pen = New-Object System.Drawing.Pen($bc, $pw)
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()

        $tile = P 42
        $tx = $cx + (P 14)
        $ty = $cy + [int](($ch - $tile) / 2)
        $tp = New-RoundPath $tx $ty $tile $tile (P 13)
        $tb = New-Object System.Drawing.SolidBrush($s.Tag.Accent)
        $g.FillPath($tb, $tp); $tb.Dispose(); $tp.Dispose()
        Draw-IconByName $g $s.Tag.Icon ($tx + $tile / 2) ($ty + $tile / 2) (P 22) ([System.Drawing.Color]::White)

        $textX = $tx + $tile + (P 13)
        $textW = $cw - ($textX - $cx) - (P 68)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Tag.Title, $Global:F.Card, (New-Object System.Drawing.Rectangle $textX, ($cy + (P 13)), $textW, (P 24)), $T.Text, $TF_ELLIP)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Tag.Sub, $Global:F.Sub, (New-Object System.Drawing.Rectangle $textX, ($cy + (P 36)), $textW, (P 18)), $T.Sub, $TF_ELLIP)

        if ($active) {
            $pw2 = P 50; $ph = P 20
            $px = $cx + $cw - $pw2 - (P 14)
            $py = $cy + [int](($ch - $ph) / 2)
            $pp = New-RoundPath $px $py $pw2 $ph (P 10)
            $pb = New-Object System.Drawing.SolidBrush (WithAlpha $s.Tag.Accent 38)
            $g.FillPath($pb, $pp); $pb.Dispose(); $pp.Dispose()
            [System.Windows.Forms.TextRenderer]::DrawText($g, "当前", $Global:F.Pill, (New-Object System.Drawing.Rectangle $px, $py, $pw2, $ph), $s.Tag.Accent, $TF_CENTER)
        }
    })

    $btn.Add_MouseEnter({ $this.Tag.State = "hover"; $this.Invalidate() })
    $btn.Add_MouseLeave({ $this.Tag.State = "normal"; $this.Invalidate() })
    $btn.Add_MouseDown({ $this.Tag.State = "pressed"; $this.Invalidate() })
    $btn.Add_MouseUp({ $this.Tag.State = "hover"; $this.Invalidate() })
    if ($OnClick) { $btn.Add_Click($OnClick) }
    $Parent.Controls.Add($btn)
    Register-ThemeControl -Control $btn -Role "bg"
    return $btn
}

function New-ActionRow {
    param($Parent, [string]$Icon, [string]$Text, [string]$Right, [int]$X, [int]$Y, [int]$W, [int]$H,
          $Accent, [bool]$IsEnabled = $true, [scriptblock]$OnClick)
    $btn = New-Object System.Windows.Forms.Button
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.FlatAppearance.MouseOverBackColor = $Global:T.Bg
    $btn.FlatAppearance.MouseDownBackColor = $Global:T.Bg
    $btn.Location = New-Object System.Drawing.Point($X, $Y)
    $btn.Size = New-Object System.Drawing.Size($W, $H)
    $btn.BackColor = $Global:T.Bg
    $btn.Text = ""
    $btn.TabStop = $false
    $btn.Cursor = if ($IsEnabled) { "Hand" } else { "Default" }
    Enable-DoubleBuffer -Control $btn
    $btn.Tag = [PSCustomObject]@{ State = "normal"; Icon = $Icon; Text = $Text; Right = $Right; Accent = $Accent; On = $IsEnabled }

    $btn.Add_Paint({
        param($s, $e)
      try {
        $g = $e.Graphics
        $T = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        $st = $s.Tag.State
        $on = [bool]$s.Tag.On
        $cw = $s.Width - (P 4); $ch = $s.Height - (P 7)
        $cx = P 2; $cy = P 1
        for ($i = 2; $i -ge 1; $i--) {
            $sp = New-RoundPath $cx ($cy + ($i * $Global:S)) $cw $ch (P 12)
            $sb = New-Object System.Drawing.SolidBrush (WithAlpha $T.Shadow 6)
            $g.FillPath($sb, $sp); $sb.Dispose(); $sp.Dispose()
        }
        $fill = $T.Card
        if ($st -eq "hover" -and $on) { $fill = MixColor $T.Card $s.Tag.Accent 0.06 }
        if ($st -eq "pressed" -and $on) { $fill = MixColor $T.Card $s.Tag.Accent 0.11 }
        $path = New-RoundPath $cx $cy $cw $ch (P 12)
        $b = New-Object System.Drawing.SolidBrush($fill)
        $g.FillPath($b, $path); $b.Dispose()
        if ($st -ne "normal" -and $on) { $bc = WithAlpha $s.Tag.Accent 95 } else { $bc = $T.Border }
        $pen = New-Object System.Drawing.Pen($bc, [float](P 1))
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()

        $tile = P 30
        $tx = $cx + (P 12)
        $ty = $cy + [int](($ch - $tile) / 2)
        $tp = New-RoundPath $tx $ty $tile $tile (P 9)
        $tileColor = if ($on) { $s.Tag.Accent } else { WithAlpha $T.Faint 70 }
        $tb = New-Object System.Drawing.SolidBrush($tileColor)
        $g.FillPath($tb, $tp); $tb.Dispose(); $tp.Dispose()
        Draw-IconByName $g $s.Tag.Icon ($tx + $tile / 2) ($ty + $tile / 2) (P 17) ([System.Drawing.Color]::White)

        $textX = $tx + $tile + (P 12)
        $textColor = if ($on) { $T.Text } else { $T.Faint }
        # 右侧药丸的宽度要按实际文字算 —— 固定留 96px 会让没有右侧文字的按钮被截断
        $rightW = 0
        if ($s.Tag.Right) {
            $rightW = [System.Windows.Forms.TextRenderer]::MeasureText($s.Tag.Right, $Global:F.Pill).Width + (P 30)
        }
        $textAvail = $cw - ($textX - $cx) - $rightW - (P 12)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Tag.Text, $Global:F.Sub, (New-Object System.Drawing.Rectangle $textX, $cy, $textAvail, $ch), $textColor, $TF_VCENTER)
        if ($s.Tag.Right) {
            $rw = [System.Windows.Forms.TextRenderer]::MeasureText($s.Tag.Right, $Global:F.Pill).Width + (P 18)
            $rh = P 21
            $rx = $cx + $cw - $rw - (P 12)
            $ry = $cy + [int](($ch - $rh) / 2)
            $rp = New-RoundPath $rx $ry $rw $rh (P 10)
            $rc = if ($on) { WithAlpha $s.Tag.Accent 34 } else { WithAlpha $T.Faint 34 }
            $rb = New-Object System.Drawing.SolidBrush($rc)
            $g.FillPath($rb, $rp); $rb.Dispose(); $rp.Dispose()
            $rtc = if ($on) { $s.Tag.Accent } else { $T.Faint }
            [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Tag.Right, $Global:F.Pill, (New-Object System.Drawing.Rectangle $rx, $ry, $rw, $rh), $rtc, $TF_CENTER)
        }
      } catch { }
    })

    $btn.Add_MouseEnter({ $this.Tag.State = "hover"; $this.Invalidate() })
    $btn.Add_MouseLeave({ $this.Tag.State = "normal"; $this.Invalidate() })
    $btn.Add_MouseDown({ $this.Tag.State = "pressed"; $this.Invalidate() })
    $btn.Add_MouseUp({ $this.Tag.State = "hover"; $this.Invalidate() })
    if ($OnClick) { $btn.Add_Click($OnClick) }
    $Parent.Controls.Add($btn)
    Register-ThemeControl -Control $btn -Role "bg"
    return $btn
}

function New-GhostButton {
    param($Parent, [string]$Text, [int]$X, [int]$Y, [int]$W, [int]$H, [scriptblock]$OnClick)
    $btn = New-Object System.Windows.Forms.Button
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.FlatAppearance.MouseOverBackColor = $Global:T.Bg
    $btn.FlatAppearance.MouseDownBackColor = $Global:T.Bg
    $btn.Location = New-Object System.Drawing.Point($X, $Y)
    $btn.Size = New-Object System.Drawing.Size($W, $H)
    $btn.BackColor = $Global:T.Bg
    $btn.Text = ""
    $btn.TabStop = $false
    $btn.Cursor = "Hand"
    Enable-DoubleBuffer -Control $btn
    $btn.Tag = [PSCustomObject]@{ State = "normal"; Text = $Text }
    $btn.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        $st = $s.Tag.State
        $cw = $s.Width - (P 4); $ch = $s.Height - (P 6)
        $cx = P 2; $cy = P 1
        $fill = $T.Ghost
        if ($st -eq "hover") { $fill = $T.GhostH }
        if ($st -eq "pressed") { $fill = MixColor $T.GhostH $T.Text 0.07 }
        $path = New-RoundPath $cx $cy $cw $ch (P 10)
        $b = New-Object System.Drawing.SolidBrush($fill)
        $g.FillPath($b, $path); $b.Dispose()
        $pen = New-Object System.Drawing.Pen($T.Border, [float](P 1))
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Tag.Text, $Global:F.Sub, (New-Object System.Drawing.Rectangle $cx, $cy, $cw, $ch), $T.Sub, $TF_CENTER)
    })
    $btn.Add_MouseEnter({ $this.Tag.State = "hover"; $this.Invalidate() })
    $btn.Add_MouseLeave({ $this.Tag.State = "normal"; $this.Invalidate() })
    $btn.Add_MouseDown({ $this.Tag.State = "pressed"; $this.Invalidate() })
    $btn.Add_MouseUp({ $this.Tag.State = "hover"; $this.Invalidate() })
    if ($OnClick) { $btn.Add_Click($OnClick) }
    $Parent.Controls.Add($btn)
    Register-ThemeControl -Control $btn -Role "bg"
    return $btn
}

function New-ThemeSwitch {
    param($Parent, [int]$X, [int]$Y, [int]$W, [int]$H, [scriptblock]$OnClick)
    $btn = New-Object System.Windows.Forms.Button
    $btn.FlatStyle = "Flat"
    $btn.FlatAppearance.BorderSize = 0
    $btn.FlatAppearance.MouseOverBackColor = $Global:T.Bg
    $btn.FlatAppearance.MouseDownBackColor = $Global:T.Bg
    $btn.Location = New-Object System.Drawing.Point($X, $Y)
    $btn.Size = New-Object System.Drawing.Size($W, $H)
    $btn.BackColor = $Global:T.Bg
    $btn.Text = ""
    $btn.TabStop = $false
    $btn.Cursor = "Hand"
    Enable-DoubleBuffer -Control $btn
    $btn.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $g.TextRenderingHint = "ClearTypeGridFit"
        $cw = $s.Width - (P 4); $ch = $s.Height - (P 6)
        $cx = P 2; $cy = P 1
        $path = New-RoundPath $cx $cy $cw $ch (P 9)
        $b = New-Object System.Drawing.SolidBrush($T.Ghost)
        $g.FillPath($b, $path); $b.Dispose()
        $pen = New-Object System.Drawing.Pen($T.Border, [float](P 1))
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
        $half = [int]($cw / 2)
        foreach ($pair in @(@("浅色", "light"), @("深色", "dark"))) {
            $label = $pair[0]; $key = $pair[1]
            $sw = if ($key -eq "light") { $half } else { $cw - $half }
            $sx = if ($key -eq "light") { $cx } else { $cx + $half }
            if ($Global:ThemeName -eq $key) {
                $sp = New-RoundPath ($sx + (P 2)) ($cy + (P 2)) ($sw - (P 4)) ($ch - (P 4)) (P 7)
                $sb = New-Object System.Drawing.SolidBrush($T.AI)
                $g.FillPath($sb, $sp); $sb.Dispose(); $sp.Dispose()
                $tc = [System.Drawing.Color]::White
            } else {
                $tc = $T.Sub
            }
            [System.Windows.Forms.TextRenderer]::DrawText($g, $label, $Global:F.Pill, (New-Object System.Drawing.Rectangle $sx, $cy, $sw, $ch), $tc, $TF_CENTER)
        }
    })
    if ($OnClick) { $btn.Add_Click($OnClick) }
    $Parent.Controls.Add($btn)
    Register-ThemeControl -Control $btn -Role "bg"
    return $btn
}

function New-StatusCard {
    param($Parent, [int]$X, [int]$Y, [int]$W, [int]$H)
    $T = $Global:T
    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point($X, $Y)
    $p.Size = New-Object System.Drawing.Size($W, $H)
    $p.BackColor = $T.Bg
    Enable-DoubleBuffer -Control $p
    $p.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        $T2 = $Global:T
        $g.SmoothingMode = "AntiAlias"
        $cw = $s.Width - (P 4); $ch = $s.Height - (P 7)
        $cx = P 2; $cy = P 1
        for ($i = 3; $i -ge 1; $i--) {
            $sp = New-RoundPath $cx ($cy + ($i * $Global:S)) $cw $ch (P 16)
            $sb = New-Object System.Drawing.SolidBrush (WithAlpha $T2.Shadow 8)
            $g.FillPath($sb, $sp); $sb.Dispose(); $sp.Dispose()
        }
        $path = New-RoundPath $cx $cy $cw $ch (P 16)
        $b = New-Object System.Drawing.SolidBrush($T2.Card)
        $g.FillPath($b, $path); $b.Dispose()
        $pen = New-Object System.Drawing.Pen($T2.Border, [float](P 1))
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
        $mode = $Global:UI.currentMode
        $dotColor = switch ($mode) {
            "game" { $T2.Game }
            "ai" { $T2.AI }
            "saver" { $T2.Saver }
            default { $T2.Sub }
        }
        $srcLabel = switch ($mode) {
            "balanced" { "系统默认" }
            "other" { "其他方案" }
            default { "控制台方案" }
        }
        $g.TextRenderingHint = "ClearTypeGridFit"
        $pw = [System.Windows.Forms.TextRenderer]::MeasureText($srcLabel, $Global:F.Pill).Width + (P 20)
        $ph = P 21
        $px = $cx + $cw - $pw - (P 14)
        $py = $cy + (P 16)
        $pp = New-RoundPath $px $py $pw $ph (P 10)
        $pb = New-Object System.Drawing.SolidBrush (WithAlpha $dotColor 34)
        $g.FillPath($pb, $pp); $pb.Dispose(); $pp.Dispose()
        [System.Windows.Forms.TextRenderer]::DrawText($g, $srcLabel, $Global:F.Pill, (New-Object System.Drawing.Rectangle $px, $py, $pw, $ph), $dotColor, $TF_CENTER)
    })
    $Parent.Controls.Add($p)
    Register-ThemeControl -Control $p -Role "bg"
    return $p
}

# ============================================================
#  状态刷新
# ============================================================
function Refresh-Status {
    if (-not $Global:UI.form) { return }
    # 一次 powercfg 调用同时拿 GUID 与名称（旧版 Detect-ModeFromSystem + Get-ActiveSchemeName 各调一次，
    # 每次刷新多起一个子进程，切换模式后界面明显顿一下）
    $info = Get-ActiveSchemeInfo
    $mode = Get-ModeFromGuid $info.Guid
    $Global:UI.currentMode = $mode
    $Global:UI.lblMode.Text = Get-ModeLabel $mode
    $planName = $info.Name
    $devText = if ($Global:HasBattery) { "笔记本" } else { "台式机" }
    $roleText = if ($Global:IsAdmin) { "管理员" } else { "标准用户" }
    $Global:UI.lblMeta.Text = "电源计划：" + $planName + "    ·    " + $devText + "    ·    " + $roleText
    $names = Get-GpuList
    $short = @($names | ForEach-Object {
        $n = $_
        $n = $n -replace "Intel\(R\) ", "Intel " -replace "\(TM\)", "" -replace "\(R\)", ""
        $n = $n -replace "NVIDIA ", "" -replace "GeForce ", ""
        $n = $n -replace " Laptop GPU", " Laptop" -replace " GPU", ""
        $n.Trim()
    })
    $gpuText = if ($short.Count -gt 0) { $short -join "   ·   " } else { "未检测到显卡信息" }
    $Global:UI.lblGpu.Text = "显卡：" + $gpuText
    $Global:UI.tip.SetToolTip($Global:UI.lblGpu, (@($names) -join "`r`n"))
    if ($Global:UI.statusCard) { $Global:UI.statusCard.Invalidate() }
    if ($Global:UI.modeRows) { foreach ($b in $Global:UI.modeRows) { $b.Invalidate() } }
    if ($Global:UI.header) { $Global:UI.header.Invalidate() }
}

function Set-Toast {
    param([string]$Text, [string]$Kind = "info")
    # Kind: info / ok / warn —— 决定状态条圆点颜色
    if ($Global:UI.lblSub) { $Global:UI.lblSub.Text = $Text }
    # 注意：这里不能写成 if ($Global:UI.toastKind) { ... } —— 那是拿旧值当条件，
    # 首次赋值前 toastKind 为空会导致圆点颜色永远停在默认色
    $Global:UI.toastKind = $Kind
    if ($Global:UI.footer) { $Global:UI.footer.Invalidate() }
}

# 原地换肤：替换全局主题后重设控件底色并强制重绘，无需销毁重建窗口
function Apply-ThemeLive {
    param($Form, [string]$ThemeName)
    if (-not $THEMES.ContainsKey($ThemeName)) { return }
    $Global:ThemeName = $ThemeName
    $Global:T = $THEMES[$ThemeName]
    $Global:Config.Theme = $ThemeName
    Save-Config $Global:Config
    $T = $Global:T

    # 记录了主题角色的控件：按角色重设底色/字色
    foreach ($c in @($Global:UI.themeControls)) {
        if (-not $c) { continue }
        try {
            switch ($c.Tag.ThemeRole) {
                "bg"     { $c.BackColor = $T.Bg }
                "card"   { $c.BackColor = $T.Card }
                "header" { $c.BackColor = $T.Header }
            }
            switch ($c.Tag.ThemeFg) {
                "text"   { $c.ForeColor = $T.Text }
                "sub"    { $c.ForeColor = $T.Sub }
                "faint"  { $c.ForeColor = $T.Faint }
            }
        } catch { }
    }
    $Form.BackColor = $T.Bg
    $Form.ForeColor = $T.Text
    Set-TitleBarTheme -Form $Form -Dark $T.DarkTitle
    # 自绘控件的颜色都从 $Global:T 读，强制重绘即可跟随新主题
    $Form.Invalidate($true)
    foreach ($c in @($Form.Controls)) { try { $c.Invalidate($true) } catch { } }
    Write-Log ("已切换到 " + $ThemeName + " 主题")
}

function Register-ThemeControl {
    # 给控件打上主题角色标记，换肤时据此重设颜色
    # Role 决定背景（bg/card/header），Fg 决定前景色（text/sub/faint）
    param($Control, [string]$Role = "", [string]$Fg = "")
    # 只有"列表根本不存在"（子窗口场景）才跳过；空列表是合法的，必须照常注册
    if ($null -eq $Global:UI.themeControls) { return }
    if (-not $Control.Tag) { $Control.Tag = [PSCustomObject]@{ ThemeRole = $Role; ThemeFg = $Fg } }
    else {
        $Control.Tag | Add-Member -NotePropertyName ThemeRole -NotePropertyValue $Role -Force
        $Control.Tag | Add-Member -NotePropertyName ThemeFg   -NotePropertyValue $Fg -Force
    }
    [void]$Global:UI.themeControls.Add($Control)
}

# ============================================================
#  子窗口：显卡分配管理
# ============================================================
# 提取 exe 自带图标给列表用。失败（无权限/文件已删）时返回 null，列表就不显示图标。
function Get-ExeIcon {
    param([string]$ExePath)
    try {
        if (-not $ExePath) { return $null }
        if (-not (Test-Path -LiteralPath $ExePath)) { return $null }
        $ico = [System.Drawing.Icon]::ExtractAssociatedIcon($ExePath)
        if ($ico) { return $ico.ToBitmap() }
    } catch { }
    return $null
}

# 常见系统/运行时进程的中文说明 —— 这些 exe 没有可读的版本信息，或版本信息是
# "Microsoft? Windows? Operating System" 这类无意义值，只能靠人工映射。
$Global:KnownProcNames = @{
    "dllhost"                = "COM 组件宿主（系统）"
    "conhost"                = "控制台窗口宿主（系统）"
    "cmd"                    = "命令提示符"
    "explorer"               = "Windows 资源管理器"
    "svchost"                = "系统服务宿主"
    "csrss"                  = "客户端运行时子系统"
    "lsass"                  = "本地安全授权服务"
    "services"               = "服务控制管理器"
    "smss"                   = "会话管理器"
    "wininit"                = "Windows 初始化"
    "winlogon"               = "Windows 登录"
    "fontdrvhost"            = "字体驱动宿主"
    "dwm"                    = "桌面窗口管理器"
    "sihost"                 = "Shell 基础结构宿主"
    "taskhostw"              = "任务宿主窗口"
    "RuntimeBroker"          = "运行时代理"
    "SearchHost"             = "Windows 搜索"
    "StartMenuExperienceHost"= "开始菜单"
    "TextInputHost"          = "输入法框架"
    "ctfmon"                 = "输入法服务"
    "audiodg"                = "音频设备图形隔离"
    "spoolsv"                = "打印后台处理"
    "WmiPrvSE"               = "WMI 提供程序宿主"
    "backgroundTaskHost"     = "后台任务宿主（系统）"
    "ApplicationFrameHost"   = "应用框架宿主（系统）"
    "AppActions"             = "应用操作服务（系统）"
    "CrossDeviceResume"      = "跨设备恢复（系统）"
    "CoreTelemetryPlugin"    = "联想设备遥测插件"
    "MessagingPlugin"        = "联想消息插件"
    "MicrosoftStartFeedProvider" = "微软开始菜单资讯"
    "crashpad_handler"       = "崩溃报告收集器"
    "nvcontainer"            = "NVIDIA 容器服务"
    "NVDisplay.Container"    = "NVIDIA 显示容器"
    "node"                   = "Node.js 运行时"
    "bun"                    = "Bun 运行时"
    "python"                 = "Python 解释器"
    "ollama"                 = "Ollama 本地大模型服务"
    "ollama app"             = "Ollama 桌面端"
    "llama-server"           = "llama.cpp 推理服务"
    "postgres"               = "PostgreSQL 数据库"
    "extension-host"         = "编辑器扩展宿主"
    "editor_sdk"             = "编辑器 SDK"
    "freight-mcp"            = "Freight MCP 服务"
    "ipf_helper"             = "Intel 创新平台框架"
    "FnHotkeyUtility"        = "联想热键工具"
    "betterleaks"            = "BetterLeaks 工具"
    "GameViewer"             = "网易UU远程"
    "AdobeIPCBroker"         = "Adobe 进程间通信服务"
    "CCXProcess"             = "Adobe Creative Cloud 内容管理"
    "AppVShNotify"           = "Office 应用虚拟化通知"
    "ElabsSSPSystemDaemon"   = "Elliptic Labs 传感器服务"
    "douyin_guard"           = "抖音守护进程"
    "DownloadSDKServer"      = "迅雷下载引擎"
    "WeChat"                 = "微信"
    "WeChatAppEx"            = "微信小程序"
    "QQ"                     = "QQ"
    "DingTalk"               = "钉钉"
    "Lark"                   = "飞书"
    "Feishu"                 = "飞书"
    "msedge"                 = "Microsoft Edge 浏览器"
    "msedgewebview2"         = "Edge WebView2 组件"
    "chrome"                 = "Google Chrome 浏览器"
    "firefox"                = "Firefox 浏览器"
    "Obsidian"               = "Obsidian 笔记"
    "Notion"                 = "Notion"
    "Telegram"               = "Telegram"
    "Discord"                = "Discord"
    "Slack"                  = "Slack"
    "Teams"                  = "Microsoft Teams"
    "OUTLOOK"                = "Outlook 邮件"
    "WINWORD"                = "Word"
    "EXCEL"                  = "Excel"
    "POWERPNT"               = "PowerPoint"
    "ONENOTE"                = "OneNote"
    "wps"                    = "WPS Office"
    "wpp"                    = "WPS 演示"
    "et"                     = "WPS 表格"
    "7zFM"                   = "7-Zip 文件管理器"
    "Everything"             = "Everything 搜索"
    "Snipaste"               = "Snipaste 截图"
    "potplayer"              = "PotPlayer 播放器"
    "vlc"                    = "VLC 播放器"
    "QQMusic"                = "QQ 音乐"
    "CloudMusic"             = "网易云音乐"
    "Code"                   = "VS Code"
    "cursor"                 = "Cursor 编辑器"
    "devenv"                 = "Visual Studio"
    "Acrobat"                = "Adobe Acrobat"
    "Photoshop"              = "Photoshop"
    "Illustrator"            = "Illustrator"
    "Premiere"               = "Premiere Pro"
    "AfterFX"                = "After Effects"
    "audition"               = "Audition"
    "Lightroom"              = "Lightroom"
    "steam"                  = "Steam"
    "steamwebhelper"         = "Steam 内置浏览器"
    "EpicGamesLauncher"      = "Epic 游戏启动器"
    "Battle.net"             = "战网"
    "wegame"                 = "WeGame"
    "hh"                     = "Windows 帮助"
    "notepad"                = "记事本"
    "mspaint"                = "画图"
    "calc"                   = "计算器"
    "taskmgr"                = "任务管理器"
    "regedit"                = "注册表编辑器"
    "mmc"                    = "Microsoft 管理控制台"
    "powershell"             = "PowerShell"
    "WindowsTerminal"        = "Windows 终端"
    "Hermes"                 = "Hermes 智能体"
    "WorkBuddy"              = "WorkBuddy"
    "Weixin"                 = "微信"
    "sandbox-center"         = "沙箱中心（开发工具）"
    "sandbox-cli"            = "沙箱命令行（开发工具）"
    "sandbox-cli-gc"         = "沙箱回收进程（开发工具）"
    "shareSender"            = "共享发送器"
    "ShellHost"              = "Shell 宿主"
    "tail"                   = "Tail 日志查看器"
    "uv"                     = "uv 包管理器"
    "uvx"                    = "uv 临时运行器"
    "Win32Controller"        = "Win32 控制器（开发工具）"
    "windows-mcp"            = "Windows MCP 服务"
    "OneDrive"               = "OneDrive 同步"
    "OneDriveStandaloneUpdater" = "OneDrive 更新器"
    "SearchIndexer"          = "Windows 搜索索引"
    "SecurityHealthHost"     = "Windows 安全中心"
    "ShellExperienceHost"    = "Shell 体验宿主"
    "System"                 = "系统内核进程"
    "Registry"               = "注册表进程"
    "MemCompression"         = "内存压缩"
    "idle"                   = "系统空闲进程"
    "rundll32"               = "DLL 运行器（系统）"
    "notepad++"              = "Notepad++ 编辑器"
    "sublime_text"           = "Sublime Text"
    "typora"                 = "Typora 编辑器"
    "Zotero"                 = "Zotero 文献管理"
    "Anki"                   = "Anki 记忆卡"
    "obs64"                  = "OBS 录屏"
    "OBS"                    = "OBS 录屏"
    "blender"                = "Blender"
    "Unity"                  = "Unity 编辑器"
    "UnrealEditor"           = "虚幻引擎编辑器"
    "Godot"                  = "Godot 引擎"
    "Navicat"                = "Navicat 数据库工具"
    "DBeaver"                = "DBeaver 数据库工具"
    "TablePlus"              = "TablePlus"
    "Docker Desktop"         = "Docker 桌面"
    "com.docker.backend"     = "Docker 后端"
    "vmware"                 = "VMware"
    "vmplayer"               = "VMware Player"
    "VirtualBox"             = "VirtualBox"
    "qemu-system-x86_64"     = "QEMU 虚拟机"
    "Charles"                = "Charles 抓包"
    "Fiddler"                = "Fiddler 抓包"
    "Wireshark"              = "Wireshark 抓包"
    "xshell"                 = "Xshell 终端"
    "mobaXterm"              = "MobaXterm 终端"
    "WinSCP"                 = "WinSCP 传输"
    "FileZilla"              = "FileZilla 传输"
    "thunderbird"            = "Thunderbird 邮件"
    "Foxmail"                = "Foxmail 邮件"
    "NeteaseMail"            = "网易邮箱"
    "YoudaoDict"             = "有道词典"
    "Eudic"                  = "欧路词典"
    "CopyTranslator"         = "CopyTranslator 翻译"
    "Quicker"                = "Quicker 效率工具"
    "utools"                 = "uTools 效率工具"
    "Listary"                = "Listary 搜索"
    "FlowLauncher"           = "Flow Launcher"
    "PowerToys"              = "PowerToys 工具集"
    "clash"                  = "Clash 代理"
    "clash-verge"            = "Clash Verge 代理"
    "v2rayN"                 = "v2rayN 代理"
    "Shadowsocks"            = "Shadowsocks 代理"
    "TunnelBear"             = "TunnelBear"
    "WireGuard"              = "WireGuard"
    "OpenVPN"                = "OpenVPN"
    "ToDesk"                 = "ToDesk 远程"
    "SunloginClient"         = "向日葵远程"
    "AnyDesk"                = "AnyDesk 远程"
    "TeamViewer"             = "TeamViewer 远程"
    "rustdesk"               = "RustDesk 远程"
    "mstsc"                  = "远程桌面连接"
}

# 取程序的可读名称。优先级：
#   1. 人工映射表（覆盖没有版本信息或版本信息无意义的系统进程）
#   2. exe 版本信息里的 FileDescription（对系统进程最准确，如"控制台窗口宿主"）
#   3. exe 版本信息里的 ProductName（对第三方软件最准确，如"网易UU远程"）
#   4. 进程名本身（兜底）
# 返回 @{ Name = 显示名; Detail = 补充说明（公司名等） }
function Get-AppDisplayName {
    param([string]$ExePath, [string]$ProcName)
    $result = [PSCustomObject]@{ Name = $ProcName; Detail = "" }
    if (-not $ProcName) { return $result }

    # 1. 人工映射（忽略大小写）
    $key = $null
    foreach ($k in $Global:KnownProcNames.Keys) {
        if ($k -eq $ProcName) { $key = $k; break }
    }
    if (-not $key) {
        foreach ($k in $Global:KnownProcNames.Keys) {
            if ($k.ToLowerInvariant() -eq $ProcName.ToLowerInvariant()) { $key = $k; break }
        }
    }
    if ($key) { $result.Name = $Global:KnownProcNames[$key] }

    # 2/3. 版本信息
    if ($ExePath) {
        try {
            $vi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($ExePath)
            if ($vi) {
                $desc = [string]$vi.FileDescription
                $prod = [string]$vi.ProductName
                $comp = [string]$vi.CompanyName
                # 过滤掉"Microsoft? Windows? Operating System"这类无意义的占位值
                $junk = @("Microsoft? Windows? Operating System", "Microsoft\\Windows\\Operating System")
                $descOk = ($desc -and ($junk -notcontains $desc))
                $prodOk = ($prod -and ($junk -notcontains $prod))
                # 人工映射优先；没有映射时才用版本信息
                if (-not $key) {
                    if ($descOk) { $result.Name = $desc }
                    elseif ($prodOk) { $result.Name = $prod }
                }
                if ($comp) { $result.Detail = $comp }
            }
        } catch { }
    }
    return $result
}

# 缩略路径：中间省略，避免长路径把列表撑得很难看
function Get-ShortPath {
    param([string]$Path, [int]$MaxLen = 58)
    if (-not $Path) { return "" }
    if ($Path.Length -le $MaxLen) { return $Path }
    $parts = $Path -split '\\'
    if ($parts.Count -le 3) { return $Path }
    $head = $parts[0] + '\' + $parts[1]
    $tail = $parts[-2] + '\' + $parts[-1]
    $room = $MaxLen - $head.Length - $tail.Length - 5
    if ($room -lt 6) { return $head + '\…\' + $tail }
    $mid = $parts[2..($parts.Count - 3)] -join '\'
    if ($mid.Length -le $room) { return $head + '\' + $mid + '\' + $tail }
    return $head + '\…\' + $tail
}

function Show-GpuManager {
    $T = $Global:T
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "应用显卡分配"
    $form.ClientSize = New-Object System.Drawing.Size((P 820), (P 640))
    $form.FormBorderStyle = "Sizable"
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.StartPosition = "CenterParent"
    $form.MinimumSize = New-Object System.Drawing.Size((P 700), (P 480))
    $form.BackColor = $T.Bg
    $form.ForeColor = $T.Text
    $form.Font = $Global:F.Sub
    $form.AutoScaleMode = "None"

    # ---- 顶部说明条：图标 + 说明文字 ----
    $hint = New-Object System.Windows.Forms.Panel
    $hint.Location = New-Object System.Drawing.Point((P 24), (P 18))
    $hint.Size = New-Object System.Drawing.Size((P 772), (P 40))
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
        $b = New-Object System.Drawing.SolidBrush (WithAlpha $T2.AI 18)
        $g.FillPath($b, $path); $b.Dispose()
        $pen = New-Object System.Drawing.Pen((WithAlpha $T2.AI 70), [float](P 1))
        $g.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
        Draw-IconByName $g "chip" (P 22) ([int]($s.Height / 2)) (P 16) $T2.AI
        [System.Windows.Forms.TextRenderer]::DrawText($g, "勾选要优先使用【集成显卡】的程序。游戏、渲染、AI 训练请勿勾选。",
            $Global:F.Sub, (New-Object System.Drawing.Rectangle (P 40), 0, ($cw - (P 52)), $s.Height), $T2.Sub, $TF_VCENTER)
    })
    $form.Controls.Add($hint)

    # ---- 列表卡片 ----
    $card = New-Object System.Windows.Forms.Panel
    $card.Location = New-Object System.Drawing.Point((P 24), (P 68))
    $card.Size = New-Object System.Drawing.Size((P 772), (P 430))
    $card.BackColor = $T.Card
    $card.Anchor = "Top,Bottom,Left,Right"
    $form.Controls.Add($card)

    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = "Details"
    $lv.CheckBoxes = $true
    $lv.FullRowSelect = $true
    $lv.GridLines = $false
    $lv.HeaderStyle = "Nonclickable"
    $lv.ShowItemToolTips = $true
    $lv.BackColor = $T.Card
    $lv.ForeColor = $T.Text
    $lv.BorderStyle = "None"
    $lv.Font = $Global:F.Sub
    $lv.Location = New-Object System.Drawing.Point((P 10), (P 10))
    $lv.Size = New-Object System.Drawing.Size((P 752), (P 410))
    $lv.Anchor = "Top,Bottom,Left,Right"
    $card.Controls.Add($lv)

    # 真实 exe 图标
    $imgList = New-Object System.Windows.Forms.ImageList
    $imgList.ImageSize = New-Object System.Drawing.Size((P 20), (P 20))
    $imgList.ColorDepth = "Depth32Bit"
    $lv.SmallImageList = $imgList

    # 列：中文可读名 / 进程名 / 偏好 / 路径
    # 列宽合计必须小于 ListView 宽度减去滚动条，否则会出现横向滚动条
    [void]$lv.Columns.Add("程序名称", (P 210))
    [void]$lv.Columns.Add("进程名", (P 138))
    [void]$lv.Columns.Add("当前偏好", (P 92))
    [void]$lv.Columns.Add("安装路径", (P 280))

    # 列表 = 正在运行的程序 ∪ 注册表里已有显卡偏好的程序。
    # 只列"运行中"会让设过偏好但当前没启动的条目在界面上永远看不到、也就永远清不掉，
    # 而批量设置后残留的恰好是这批没在运行的程序。
    $exeMap = Get-RunningExeMap
    $paths = @($exeMap.Keys)
    $Global:GpuMgrIdle = @{}
    $seen = @{}
    foreach ($k in @($exeMap.Keys)) { $seen[$k.ToLowerInvariant()] = $true }
    $extra = @()
    foreach ($rp in @((Get-GpuPreferenceMap -Force).Keys)) {
        if (-not $rp) { continue }
        # 跳过 DirectXUserGlobalSettings 这类非路径键和失效条目
        if ($rp -notmatch '\\' -or $rp -notmatch '\.exe$') { continue }
        if ($seen.ContainsKey($rp.ToLowerInvariant())) { continue }
        $extra += $rp
    }
    foreach ($rp in ($extra | Sort-Object)) {
        $paths += $rp
        $exeMap[$rp] = [System.IO.Path]::GetFileNameWithoutExtension($rp)
        $Global:GpuMgrIdle[$rp.ToLowerInvariant()] = $true
    }
    $Global:GpuMgrPaths = $paths
    $Global:GpuMgrList = $lv
    # 常见"该走集显"的轻量应用关键词（聊天/办公/浏览器/编辑器）
    $likely = @("WeChat", "QQ", "DingTalk", "Lark", "Feishu", "chrome", "msedge", "Edge", "Explorer", "notepad",
                "Word", "EXCEL", "POWERPNT", "Outlook", "Teams", "Slack", "Everything", "7zFM", "WPS", "wps",
                "Code", "cursor", "Obsidian", "Acrobat", "Notion", "Telegram", "Discord", "winword", "msedgewebview2",
                "QQMusic", "CloudMusic", "potplayer", "vlc", "Snipaste", "Todo", "WorkBuddy", "hermes", "node")
    if ($paths.Count -eq 0) {
        [void]$lv.Items.Add((New-Object System.Windows.Forms.ListViewItem("（未检测到可管理的运行中程序）")))
    } else {
        for ($i = 0; $i -lt $paths.Count; $i++) {
            $p0 = $paths[$i]
            $pn = $exeMap[$p0]
            $idle = $Global:GpuMgrIdle.ContainsKey(([string]$p0).ToLowerInvariant())
            $pnDisp = if ($idle) { "未运行 · " + $pn } else { [string]$pn }
            $pref = Get-GpuPreferenceLabel -ExePath $p0
            # 中文可读名（人工映射 > 版本信息 > 进程名）
            $dn = Get-AppDisplayName -ExePath $p0 -ProcName $pn
            $item = New-Object System.Windows.Forms.ListViewItem([string]$dn.Name)
            $tipLines = @("进程名：" + $pn)
            if ($idle) { $tipLines += "状态：当前未运行（条目来自注册表里已有的显卡偏好，可直接恢复系统默认）" }
            if ($dn.Detail) { $tipLines += "厂商：" + $dn.Detail }
            $tipLines += "路径：" + $p0
            $tipLines += "当前偏好：" + $pref
            $item.ToolTipText = ($tipLines -join "`r`n")
            $bmp = Get-ExeIcon -ExePath $p0
            if ($bmp) {
                # Images.Add() 无返回值：先 Add，再用 Count-1 作为该图标的索引
                try {
                    [void]$imgList.Images.Add($bmp)
                    $item.ImageIndex = $imgList.Images.Count - 1
                } catch { }
                # 同上：Add 后保留 Bitmap，ImageList 句柄创建时还要读取它
            }
            $subProc = $item.SubItems.Add($pnDisp)
            $sub1 = $item.SubItems.Add([string]$pref)
            $sub2 = $item.SubItems.Add((Get-ShortPath -Path $p0 -MaxLen 44))
            $item.UseItemStyleForSubItems = $false
            try {
                # 进程名用次要色，与中文名区分层次
                $subProc.ForeColor = $T.Faint
                $subProc.Font = $Global:F.Tiny
                $sub1.ForeColor = switch ($pref) {
                    "集显(省电)"   { $T.Saver }
                    "独显(高性能)" { $T.Game }
                    default        { $T.Faint }
                }
                $sub1.Font = $Global:F.Pill
                $sub2.ForeColor = $T.Faint
                $sub2.Font = $Global:F.Tiny
            } catch { }
            [void]$lv.Items.Add($item)
            # 默认一律不勾选：按关键词预勾选会让一次点击改写几十个程序的显卡偏好，
            # 误触代价太大。推荐项改为显式按钮（见下方「勾选推荐项」）。
        }
    }

    # ---- 底部：统计 + 按钮 ----
    $stat = New-Object System.Windows.Forms.Label
    $stat.Location = New-Object System.Drawing.Point((P 26), (P 508))
    $stat.Size = New-Object System.Drawing.Size((P 320), (P 20))
    $stat.ForeColor = $T.Faint
    $stat.BackColor = $T.Bg
    $stat.Font = $Global:F.Tiny
    $stat.Anchor = "Bottom,Left"
    $form.Controls.Add($stat)
    $Global:GpuMgrStat = $stat
    $lv.Add_ItemChecked({
        try {
            $c = 0
            foreach ($it in $Global:GpuMgrList.Items) { if ($it.Checked) { $c++ } }
            $Global:GpuMgrStat.Text = "共 " + $Global:GpuMgrList.Items.Count + " 个程序，已勾选 " + $c + " 个"
        } catch { }
    })
    $c0 = 0
    foreach ($it in $lv.Items) { if ($it.Checked) { $c0++ } }
    $stat.Text = "共 " + $lv.Items.Count + " 个程序，已勾选 " + $c0 + " 个"

    # 推荐项 = 关键词命中的轻量应用（聊天/办公/浏览器/编辑器）。
    # 只负责"勾选"，真正生效仍要用户再点「所选切到集成显卡」，保留人工确认。
    $btnRec = New-GhostButton -Parent $form -Text "勾选推荐项（轻量应用）" -X (P 560) -Y (P 500) -W (P 236) -H (P 32) -OnClick {
        $n = 0
        $cnt = [Math]::Min($Global:GpuMgrList.Items.Count, $Global:GpuMgrPaths.Count)
        for ($i = 0; $i -lt $cnt; $i++) {
            $it = $Global:GpuMgrList.Items[$i]
            if ($it.Checked) { continue }
            $pn = $exeMap[$Global:GpuMgrPaths[$i]]
            if (-not $pn) { continue }
            $hit = $false
            foreach ($kw in $likely) { if ($pn -like ("*" + $kw + "*")) { $hit = $true; break } }
            if (-not $hit) { continue }
            if ((Get-GpuPreferenceLabel -ExePath $Global:GpuMgrPaths[$i]) -eq "集显(省电)") { continue }
            try { $it.Checked = $true; $n++ } catch { }
        }
        Set-Toast ("已勾选 " + $n + " 个推荐项，确认后再点「所选切到集成显卡」") "info"
    }
    $btnRec.Anchor = "Bottom,Right"

    $btnA = New-ActionRow -Parent $form -Icon "chip" -Text "所选切到集成显卡" -Right "" -X (P 24) -Y (P 536) -W (P 246) -H (P 44) -Accent $T.Saver -OnClick {
        $n = 0
        for ($i = 0; $i -lt $Global:GpuMgrPaths.Count; $i++) {
            if ($Global:GpuMgrList.Items[$i].Checked) {
                if (Set-GpuPreference -ExePath $Global:GpuMgrPaths[$i] -Preference 1) {
                    $n++
                    try {
                        $Global:GpuMgrList.Items[$i].SubItems[2].Text = "集显(省电)"
                        $Global:GpuMgrList.Items[$i].SubItems[2].ForeColor = $Global:T.Saver
                    } catch { }
                }
            }
        }
        Write-Log ("手动把 " + $n + " 个程序设为优先集显")
        [void][System.Windows.Forms.MessageBox]::Show("已把 $n 个程序设为优先使用集成显卡。`r`n正在运行的程序需要重启才会真正切换显卡。", "完成")
    }
    $btnA.Anchor = "Bottom,Left"

    $btnB = New-ActionRow -Parent $form -Icon "refresh" -Text "所选恢复系统默认" -Right "" -X (P 287) -Y (P 536) -W (P 246) -H (P 44) -Accent $T.Neutral -OnClick {
        $n = 0; $skip = 0
        for ($i = 0; $i -lt $Global:GpuMgrPaths.Count; $i++) {
            if ($Global:GpuMgrList.Items[$i].Checked) {
                if (Clear-GpuPreference -ExePath $Global:GpuMgrPaths[$i]) { $n++ } else { $skip++ }
                try {
                    $Global:GpuMgrList.Items[$i].SubItems[2].Text = "系统默认"
                    $Global:GpuMgrList.Items[$i].SubItems[2].ForeColor = $Global:T.Faint
                } catch { }
            }
        }
        Write-Log ("手动把 " + $n + " 个程序恢复系统默认显卡" + $(if ($skip -gt 0) { "，另有 " + $skip + " 个本来就没有偏好项" } else { "" }))
        $tip = "已恢复 $n 个程序为系统默认显卡选择。"
        if ($skip -gt 0) { $tip += "`r`n另有 $skip 个程序本来就没有单独设置过偏好，无需恢复。" }
        [void][System.Windows.Forms.MessageBox]::Show($tip, "完成")
    }
    $btnB.Anchor = "Bottom,Left"

    $btnC = New-ActionRow -Parent $form -Icon "broom" -Text "全选 / 取消全选" -Right "" -X (P 550) -Y (P 536) -W (P 246) -H (P 44) -Accent $T.Teal -OnClick {
        try {
            $all = $true
            foreach ($it in $Global:GpuMgrList.Items) { if (-not $it.Checked) { $all = $false; break } }
            foreach ($it in $Global:GpuMgrList.Items) { $it.Checked = (-not $all) }
        } catch { }
    }
    $btnC.Anchor = "Bottom,Right"

    $form.Add_Shown({
        try {
            Set-TitleBarTheme -Form $this -Dark $Global:T.DarkTitle
            Set-WindowRounded -Form $this
        } catch { }
    })
    [void]$form.ShowDialog()
    $Global:GpuMgrPaths = $null
    $Global:GpuMgrList = $null
    $Global:GpuMgrStat = $null
    $Global:GpuPrefCache = $null      # 窗口内可能改过偏好，离开时丢弃缓存
}

function Fill-UsageListView {
    param($ListView, $StatusLabel)
    # 已有任务在跑就不重复起（连点"重新检测"会堆一堆 Runspace）
    if ($Global:GpuAsyncState -and (-not $Global:GpuAsyncState.Done)) {
        $StatusLabel.Text = "● 正在检测，请稍候…"
        $StatusLabel.ForeColor = $Global:T.Gold
        return
    }
    $StatusLabel.Text = "● 正在后台检测，约 3 秒…（窗口可正常操作）"
    $StatusLabel.ForeColor = $Global:T.Gold
    $StatusLabel.Refresh()
    $Global:GpuAsyncState = Start-GpuUsageAsync -ListView $ListView -StatusLabel $StatusLabel
    if ($Global:GpuAsyncState.Error) {
        # Runspace 起不来就退回同步，保证功能不丢
        Write-Log ("异步采集不可用，改用同步: " + $Global:GpuAsyncState.Error)
        $Global:GpuAsyncState = $null
        $StatusLabel.Text = "● 正在检测，约 3 秒…"
        $StatusLabel.Refresh()
        try { Render-GpuUsage -ListView $ListView -StatusLabel $StatusLabel -Data (Get-GpuUsageRaw) }
        catch {
            $StatusLabel.Text = "○ 本机不支持该性能计数器，无法检测"
            $StatusLabel.ForeColor = $Global:T.Faint
            Write-Log ("采集显卡占用失败: " + $_.Exception.Message)
        }
    }
}

# 窗口关闭时收尾：停 Timer、释放 Runspace，避免后台线程访问已释放的控件
function Stop-GpuUsageAsync {
    $st = $Global:GpuAsyncState
    if (-not $st) { return }
    $Global:GpuAsyncState = $null
    try { if ($st.Timer) { $st.Timer.Stop(); $st.Timer.Dispose() } } catch { }
    try { if ($st.PS) { $st.PS.Stop(); $st.PS.Dispose() } } catch { }
    try { if ($st.RS) { $st.RS.Dispose() } } catch { }
}

function Show-GpuUsage {
    $T = $Global:T
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "当前显卡占用"
    $form.ClientSize = New-Object System.Drawing.Size((P 860), (P 580))
    $form.FormBorderStyle = "Sizable"
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.StartPosition = "CenterParent"
    $form.MinimumSize = New-Object System.Drawing.Size((P 700), (P 420))
    $form.BackColor = $T.Bg
    $form.ForeColor = $T.Text
    $form.Font = $Global:F.Sub
    $form.AutoScaleMode = "None"

    $status = New-Object System.Windows.Forms.Label
    $status.Location = New-Object System.Drawing.Point((P 26), (P 18))
    $status.Size = New-Object System.Drawing.Size((P 800), (P 22))
    $status.ForeColor = $T.Gold
    $status.BackColor = $T.Bg
    $status.Font = $Global:F.Pill
    $status.Anchor = "Top,Left,Right"
    $status.Text = "准备检测…"
    $form.Controls.Add($status)

    $card = New-Object System.Windows.Forms.Panel
    $card.Location = New-Object System.Drawing.Point((P 24), (P 48))
    $card.Size = New-Object System.Drawing.Size((P 812), (P 430))
    $card.BackColor = $T.Card
    $card.Anchor = "Top,Bottom,Left,Right"
    $form.Controls.Add($card)

    $lv = New-Object System.Windows.Forms.ListView
    $lv.View = "Details"
    $lv.FullRowSelect = $true
    $lv.GridLines = $false
    $lv.HeaderStyle = "Nonclickable"
    $lv.ShowItemToolTips = $true
    $lv.BackColor = $T.Card
    $lv.ForeColor = $T.Text
    $lv.BorderStyle = "None"
    $lv.Font = $Global:F.Sub
    $lv.Location = New-Object System.Drawing.Point((P 10), (P 10))
    $lv.Size = New-Object System.Drawing.Size((P 792), (P 410))
    $lv.Anchor = "Top,Bottom,Left,Right"
    $imgList = New-Object System.Windows.Forms.ImageList
    $imgList.ImageSize = New-Object System.Drawing.Size((P 20), (P 20))
    $imgList.ColorDepth = "Depth32Bit"
    $lv.SmallImageList = $imgList
    $Global:UsageImgList = $imgList
    [void]$lv.Columns.Add("程序名称", (P 170))
    [void]$lv.Columns.Add("进程名", (P 118))
    [void]$lv.Columns.Add("PID", (P 52))
    [void]$lv.Columns.Add("正在使用的显卡", (P 168))
    [void]$lv.Columns.Add("占用率", (P 62))
    [void]$lv.Columns.Add("引擎", (P 60))
    [void]$lv.Columns.Add("偏好", (P 78))
    $card.Controls.Add($lv)

    $Global:UsageList = $lv
    $Global:UsageStatus = $status
    $form.Add_Shown({
        try {
            Set-TitleBarTheme -Form $this -Dark $Global:T.DarkTitle
            Set-WindowRounded -Form $this
        } catch { }
        Fill-UsageListView -ListView $Global:UsageList -StatusLabel $Global:UsageStatus
    })

    $b1 = New-ActionRow -Parent $form -Icon "refresh" -Text "重新检测" -Right "" -X (P 24) -Y (P 490) -W (P 200) -H (P 44) -Accent $T.AI -OnClick {
        Fill-UsageListView -ListView $Global:UsageList -StatusLabel $Global:UsageStatus
    }
    $b1.Anchor = "Bottom,Left"
    $b2 = New-GhostButton -Parent $form -Text "关闭" -X (P 636) -Y (P 496) -W (P 200) -H (P 34) -OnClick { $form.Close() }
    $b2.Anchor = "Bottom,Right"
    # 关闭前先收掉后台采集任务，否则回调会碰到已释放的控件
    $form.Add_FormClosing({ Stop-GpuUsageAsync })
    [void]$form.ShowDialog()
    Stop-GpuUsageAsync
    $Global:UsageList = $null
    $Global:UsageStatus = $null
}

# ============================================================
#  子窗口：操作日志
# ============================================================
function Show-LogWindow {
    $T = $Global:T
    $form = New-Object System.Windows.Forms.Form
    $form.Text = "操作日志"
    $form.ClientSize = New-Object System.Drawing.Size((P 700), (P 500))
    $form.FormBorderStyle = "Sizable"
    $form.StartPosition = "CenterParent"
    $form.BackColor = $T.Bg
    $form.ForeColor = $T.Text
    $form.Font = $Global:F.Sub
    $form.AutoScaleMode = "None"
    $form.MinimumSize = New-Object System.Drawing.Size((P 520), (P 360))

    $card = New-Object System.Windows.Forms.Panel
    $card.Location = New-Object System.Drawing.Point((P 20), (P 20))
    $card.Size = New-Object System.Drawing.Size((P 660), (P 420))
    $card.BackColor = $T.Card
    $card.Anchor = "Top,Bottom,Left,Right"
    $form.Controls.Add($card)

    $box = New-Object System.Windows.Forms.TextBox
    $box.Multiline = $true
    $box.ScrollBars = "Vertical"
    $box.ReadOnly = $true
    $box.BorderStyle = "None"
    $box.BackColor = $T.Card
    $box.ForeColor = $T.Text
    $box.Font = $Global:F.Mono
    $box.Location = New-Object System.Drawing.Point((P 10), (P 10))
    $box.Size = New-Object System.Drawing.Size((P 640), (P 400))
    $box.Anchor = "Top,Bottom,Left,Right"
    $lines = @(Read-LogTail -Count 400)
    if ($lines.Count -eq 0) { $lines = @("（暂无日志）") }
    $box.Text = ($lines -join "`r`n")
    $box.SelectionStart = $box.Text.Length
    $box.ScrollToCaret()
    $card.Controls.Add($box)

    $p = New-Object System.Windows.Forms.Panel
    $p.Location = New-Object System.Drawing.Point((P 20), (P 452))
    $p.Size = New-Object System.Drawing.Size((P 660), (P 36))
    $p.BackColor = $T.Bg
    $p.Anchor = "Bottom,Left,Right"
    $form.Controls.Add($p)
    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = "日志文件：" + $LOG_PATH
    $hint.Location = New-Object System.Drawing.Point(0, (P 9))
    $hint.Size = New-Object System.Drawing.Size((P 480), (P 20))
    $hint.ForeColor = $T.Faint
    $hint.BackColor = $T.Bg
    $hint.Font = $Global:F.Tiny
    $p.Controls.Add($hint)
    New-GhostButton -Parent $p -Text "关闭" -X (P 486) -Y 0 -W (P 120) -H (P 34) -OnClick { $form.Close() } | Out-Null
    $form.Add_Shown({
        try {
            Set-TitleBarTheme -Form $this -Dark $Global:T.DarkTitle
            Set-WindowRounded -Form $this
        } catch { }
    })
    [void]$form.ShowDialog()
}

# ============================================================
#  主窗口
# ============================================================