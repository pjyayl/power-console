function Write-TextFileSafe {
    param([string]$Path, [string]$Text)
    for ($i = 0; $i -lt 6; $i++) {
        try {
            $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Create, [System.IO.FileAccess]::Write, [System.IO.FileShare]::ReadWrite)
            $sw = New-Object System.IO.StreamWriter($fs, (New-Object System.Text.UTF8Encoding($false)))
            $sw.Write($Text); $sw.Flush(); $sw.Dispose(); $fs.Dispose()
            return $true
        } catch { Start-Sleep -Milliseconds 180 }
    }
    return $false
}

function Read-TextFileSafe {
    param([string]$Path)
    for ($i = 0; $i -lt 6; $i++) {
        try {
            $fs = New-Object System.IO.FileStream($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
            $sr = New-Object System.IO.StreamReader($fs, [System.Text.Encoding]::UTF8)
            $txt = $sr.ReadToEnd(); $sr.Dispose(); $fs.Dispose()
            return $txt
        } catch { Start-Sleep -Milliseconds 180 }
    }
    return $null
}

# ============================================================
#  配置读写
# ============================================================
function Load-Config {
    $cfg = [PSCustomObject]@{
        Theme        = "light"
        LastMode     = "balanced"
        ModeTime     = ""
        SchemeGame   = ""
        SchemeAI     = ""
        SchemeSaver  = ""
        X            = 0
        Y            = 0
        W            = 0          # 窗口内容区宽高（设计稿单位，0=用默认）
        H            = 0
    }
    try {
        if (Test-Path -LiteralPath $CFG_PATH) {
            $raw = Read-TextFileSafe -Path $CFG_PATH | ConvertFrom-Json
            foreach ($p in $raw.PSObject.Properties) {
                if ($cfg.PSObject.Properties.Name -contains $p.Name) { $cfg.($p.Name) = $p.Value }
            }
        }
    } catch { }
    return $cfg
}
function Save-Config {
    param($cfg)
    try { Write-TextFileSafe -Path $CFG_PATH -Text ($cfg | ConvertTo-Json -Depth 4) | Out-Null } catch { }
}

$Global:Config = Load-Config
$Global:ThemeName = $Global:Config.Theme

# GUI/守护才需要主题表与字体，纯 CLI 不加载 WinForms/Drawing（入口的 GUI 分支会调）
function Init-GuiTheme {
    $themes = Get-ThemeTable
    if (-not $themes.ContainsKey($Global:ThemeName)) { $Global:ThemeName = "light" }
    $Global:T = $themes[$Global:ThemeName]
}

# ============================================================
#  字体
# ============================================================
$FONT_UI = "Microsoft YaHei UI"
$Global:F = @{}
function Init-Fonts {
    # 不依赖 $Global:F 是否已经在别处建好：这里自建一份，避免"属性 Title 找不到"
    $F = @{}
    $F.Title  = New-Object System.Drawing.Font($FONT_UI, 19, [System.Drawing.FontStyle]::Bold)
    $F.H1     = New-Object System.Drawing.Font($FONT_UI, 15, [System.Drawing.FontStyle]::Bold)
    $F.Card   = New-Object System.Drawing.Font($FONT_UI, 11, [System.Drawing.FontStyle]::Bold)
    $F.Sub    = New-Object System.Drawing.Font($FONT_UI, 8.8)
    $F.Tiny   = New-Object System.Drawing.Font($FONT_UI, 8.2)
    $F.Pill   = New-Object System.Drawing.Font($FONT_UI, 7.8, [System.Drawing.FontStyle]::Bold)
    $F.Mono   = New-Object System.Drawing.Font("Consolas", 9)
    $Global:F = $F
}

$TF_CENTER = [System.Windows.Forms.TextFormatFlags]::HorizontalCenter -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter
$TF_LEFT   = [System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::Top
$TF_ELLIP  = $TF_LEFT -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
$TF_VCENTER= [System.Windows.Forms.TextFormatFlags]::Left -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter -bor [System.Windows.Forms.TextFormatFlags]::EndEllipsis
$TF_RIGHT  = [System.Windows.Forms.TextFormatFlags]::Right -bor [System.Windows.Forms.TextFormatFlags]::VerticalCenter

# ============================================================
#  绘图基础
# ============================================================
function New-RoundPath {
    param([single]$X, [single]$Y, [single]$W, [single]$H, [single]$Radius)
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    if ($W -le 0 -or $H -le 0) { return $path }
    $d = [Math]::Min($Radius * 2, [Math]::Min($W, $H))
    if ($d -lt 1) { $d = 1 }
    $path.AddArc($X, $Y, $d, $d, 180, 90)
    $path.AddArc($X + $W - $d, $Y, $d, $d, 270, 90)
    $path.AddArc($X + $W - $d, $Y + $H - $d, $d, $d, 0, 90)
    $path.AddArc($X, $Y + $H - $d, $d, $d, 90, 90)
    $path.CloseFigure()
    return $path
}

# 卡片阴影统一画法：同路径向下错位三层半透明叠印（旧版每个控件各画一遍，偏移与透明度还对不齐）
function Draw-CardShadow {
    param($Graphics, [single]$X, [single]$Y, [single]$W, [single]$H, [single]$Radius, [int]$Layers = 3)
    $alpha = $Global:T.ShadowHi
    for ($i = $Layers; $i -ge 1; $i--) {
        $sp = New-RoundPath $X ($Y + ($i * $Global:S)) $W $H $Radius
        $sb = New-Object System.Drawing.SolidBrush (WithAlpha $Global:T.Shadow $alpha)
        $Graphics.FillPath($sb, $sp); $sb.Dispose(); $sp.Dispose()
    }
}

function Enable-DoubleBuffer {
    param($Control)
    try {
        $flags = [System.Reflection.BindingFlags]"Instance,NonPublic"
        $prop = $Control.GetType().GetProperty("DoubleBuffered", $flags)
        if ($prop) { $prop.SetValue($Control, $true, $null) }
    } catch { }
}

function Set-TitleBarTheme {
    param($Form, [int]$Dark)
    try {
        $v = $Dark
        [void][NativeApi]::DwmSetWindowAttribute($Form.Handle, 20, [ref]$v, 4)
        [void][NativeApi]::DwmSetWindowAttribute($Form.Handle, 19, [ref]$v, 4)
    } catch { }
}

function Set-WindowRounded {
    # Windows 11 圆角窗口（DWMWA_WINDOW_CORNER_PREFERENCE = 33，值 2 = 圆角）
    # 旧系统上 DwmSetWindowAttribute 会返回错误码，静默忽略即可
    param($Form, [int]$Mode = 2)
    try {
        $v = $Mode
        [void][NativeApi]::DwmSetWindowAttribute($Form.Handle, 33, [ref]$v, 4)
    } catch { }
}

# ---------- 矢量图标 ----------
function Draw-Gamepad {
    param($g, [single]$cx, [single]$cy, [single]$size, $color)
    $pen = New-Object System.Drawing.Pen($color, [Math]::Max(1.4, $size * 0.085))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    $brush = New-Object System.Drawing.SolidBrush($color)
    $w = $size; $h = $size * 0.6
    $path = New-RoundPath -X ($cx - $w / 2) -Y ($cy - $h / 2) -W $w -H $h -Radius ($h / 2)
    $g.DrawPath($pen, $path)
    $padCx = $cx - $w * 0.26; $arm = $size * 0.1
    $g.DrawLine($pen, ($padCx - $arm), $cy, ($padCx + $arm), $cy)
    $g.DrawLine($pen, $padCx, ($cy - $arm), $padCx, ($cy + $arm))
    $btnR = $size * 0.065
    $g.FillEllipse($brush, ($cx + $w * 0.16 - $btnR), ($cy - $h * 0.2 - $btnR), ($btnR * 2), ($btnR * 2))
    $g.FillEllipse($brush, ($cx + $w * 0.32 - $btnR), ($cy + $h * 0.06 - $btnR), ($btnR * 2), ($btnR * 2))
    $pen.Dispose(); $brush.Dispose(); $path.Dispose()
}

function Draw-Bolt {
    param($g, [single]$cx, [single]$cy, [single]$size, $color)
    $brush = New-Object System.Drawing.SolidBrush($color)
    # 高度收一档、宽度放宽：旧版 0.54×size 太瘦，和同行其它图标（约 0.8 倍外框）放一起明显单薄
    $w = $size * 0.68; $h = $size * 0.92
    $pts = @(
        (New-Object System.Drawing.PointF(($cx + $w * 0.14), ($cy - $h / 2))),
        (New-Object System.Drawing.PointF(($cx - $w * 0.4), ($cy + $h * 0.08))),
        (New-Object System.Drawing.PointF($cx, ($cy + $h * 0.08))),
        (New-Object System.Drawing.PointF(($cx - $w * 0.14), ($cy + $h / 2))),
        (New-Object System.Drawing.PointF(($cx + $w * 0.4), ($cy - $h * 0.08))),
        (New-Object System.Drawing.PointF($cx, ($cy - $h * 0.08)))
    )
    $g.FillPolygon($brush, $pts)
    $brush.Dispose()
}

function Draw-Battery {
    param($g, [single]$cx, [single]$cy, [single]$size, $color)
    $pen = New-Object System.Drawing.Pen($color, [Math]::Max(1.4, $size * 0.085))
    $w = $size; $h = $size * 0.5
    $bodyRect = New-Object System.Drawing.RectangleF(($cx - $w / 2), ($cy - $h / 2), ($w * 0.84), $h)
    $path = New-RoundPath -X $bodyRect.X -Y $bodyRect.Y -W $bodyRect.Width -H $bodyRect.Height -Radius ($h * 0.24)
    $g.DrawPath($pen, $path)
    $brush = New-Object System.Drawing.SolidBrush($color)
    $nubW = $w * 0.07; $nubH = $h * 0.36
    $g.FillRectangle($brush, ($bodyRect.X + $bodyRect.Width), ($cy - $nubH / 2), $nubW, $nubH)
    $innerPad = $h * 0.24
    $fillW = $bodyRect.Width * 0.56
    $g.FillRectangle($brush, ($bodyRect.X + $innerPad), ($bodyRect.Y + $innerPad), $fillW, ($bodyRect.Height - $innerPad * 2))
    $pen.Dispose(); $brush.Dispose(); $path.Dispose()
}

function Draw-Chip {
    param($g, [single]$cx, [single]$cy, [single]$size, $color)
    $pen = New-Object System.Drawing.Pen($color, [Math]::Max(1.2, $size * 0.08))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    $w = $size * 0.56; $h = $size * 0.56
    $x = $cx - $w / 2; $y = $cy - $h / 2
    $path = New-RoundPath -X $x -Y $y -W $w -H $h -Radius ($w * 0.16)
    $g.DrawPath($pen, $path)
    $pinLen = $size * 0.13
    foreach ($p in @(0.3, 0.7)) {
        $px = $x + $w * $p
        $g.DrawLine($pen, $px, $y, $px, ($y - $pinLen))
        $g.DrawLine($pen, $px, ($y + $h), $px, ($y + $h + $pinLen))
        $py = $y + $h * $p
        $g.DrawLine($pen, $x, $py, ($x - $pinLen), $py)
        $g.DrawLine($pen, ($x + $w), $py, ($x + $w + $pinLen), $py)
    }
    $pen.Dispose(); $path.Dispose()
}

function Draw-Gauge {
    param($g, [single]$cx, [single]$cy, [single]$size, $color)
    $pen = New-Object System.Drawing.Pen($color, [Math]::Max(1.4, $size * 0.09))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    $r = $size * 0.44
    $rect = New-Object System.Drawing.RectangleF(($cx - $r), ($cy - $r), ($r * 2), ($r * 2))
    $g.DrawArc($pen, $rect, 140, 260)
    $needleLen = $r * 0.7
    $angle = 250 * [Math]::PI / 180
    $g.DrawLine($pen, $cx, $cy, ($cx + $needleLen * [Math]::Cos($angle)), ($cy + $needleLen * [Math]::Sin($angle)))
    $brush = New-Object System.Drawing.SolidBrush($color)
    $g.FillEllipse($brush, ($cx - $size * 0.055), ($cy - $size * 0.055), ($size * 0.11), ($size * 0.11))
    $pen.Dispose(); $brush.Dispose()
}

function Draw-Broom {
    param($g, [single]$cx, [single]$cy, [single]$size, $color)
    $pen = New-Object System.Drawing.Pen($color, [Math]::Max(1.4, $size * 0.09))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    $r = $size * 0.4
    $rect = New-Object System.Drawing.RectangleF(($cx - $r), ($cy - $r), ($r * 2), ($r * 2))
    $g.DrawArc($pen, $rect, -40, 275)
    $angle = 250 * [Math]::PI / 180
    $ax = $cx + $r * [Math]::Cos($angle); $ay = $cy + $r * [Math]::Sin($angle)
    $brush = New-Object System.Drawing.SolidBrush($color)
    $tipAngle = $angle - [Math]::PI / 2
    $len = $size * 0.17
    $p1 = New-Object System.Drawing.PointF(($ax + $len * [Math]::Cos($tipAngle - 0.5)), ($ay + $len * [Math]::Sin($tipAngle - 0.5)))
    $p2 = New-Object System.Drawing.PointF(($ax + $len * [Math]::Cos($tipAngle + 2.2)), ($ay + $len * [Math]::Sin($tipAngle + 2.2)))
    $g.FillPolygon($brush, @((New-Object System.Drawing.PointF($ax, $ay)), $p1, $p2))
    $pen.Dispose(); $brush.Dispose()
}

function Draw-Refresh {
    param($g, [single]$cx, [single]$cy, [single]$size, $color)
    $pen = New-Object System.Drawing.Pen($color, [Math]::Max(1.2, $size * 0.08))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    # 半径与其他圆形图标对齐（旧版 0.36 明显偏小一圈）
    $r = $size * 0.42
    $rect = New-Object System.Drawing.RectangleF(($cx - $r), ($cy - $r), ($r * 2), ($r * 2))
    $g.DrawArc($pen, $rect, 30, 290)
    $brush = New-Object System.Drawing.SolidBrush($color)
    $angle = 320 * [Math]::PI / 180
    $ax = $cx + $r * [Math]::Cos($angle); $ay = $cy + $r * [Math]::Sin($angle)
    $g.FillPolygon($brush, @(
        (New-Object System.Drawing.PointF($ax, ($ay - $size * 0.1))),
        (New-Object System.Drawing.PointF(($ax + $size * 0.14), $ay)),
        (New-Object System.Drawing.PointF($ax, ($ay + $size * 0.1)))
    ))
    $pen.Dispose(); $brush.Dispose()
}

function Draw-History {
    param($g, [single]$cx, [single]$cy, [single]$size, $color)
    $pen = New-Object System.Drawing.Pen($color, [Math]::Max(1.2, $size * 0.08))
    $pen.StartCap = "Round"; $pen.EndCap = "Round"
    $r = $size * 0.38
    $rect = New-Object System.Drawing.RectangleF(($cx - $r), ($cy - $r), ($r * 2), ($r * 2))
    $g.DrawEllipse($pen, $rect)
    $g.DrawLine($pen, $cx, $cy, $cx, ($cy - $r * 0.55))
    $g.DrawLine($pen, $cx, $cy, ($cx + $r * 0.5), $cy)
    $pen.Dispose()
}

# 按 accent 颜色反查主题里的前景键（图标画在彩色块上时用，避免白图标落在亮色块上读不清）
function Get-OnAccentColor {
    param($Accent, $T)
    if (-not $T) { return [System.Drawing.Color]::White }
    if ($Accent -eq $T.Game) { return $T.OnGame }
    if ($Accent -eq $T.AI) { return $T.OnAI }
    if ($Accent -eq $T.Saver) { return $T.OnSaver }
    if ($Accent -eq $T.Gold) { return $T.OnGold }
    if ($Accent -eq $T.Teal) { return $T.OnTeal }
    if ($Accent -eq $T.Purple) { return $T.OnPurple }
    return [System.Drawing.Color]::White
}

function Draw-IconByName {
    param($g, [string]$name, [single]$cx, [single]$cy, [single]$size, $color)
    switch ($name) {
        'gamepad' { Draw-Gamepad $g $cx $cy $size $color }
        'bolt'    { Draw-Bolt $g $cx $cy $size $color }
        'battery' { Draw-Battery $g $cx $cy $size $color }
        'chip'    { Draw-Chip $g $cx $cy $size $color }
        'gauge'   { Draw-Gauge $g $cx $cy $size $color }
        'broom'   { Draw-Broom $g $cx $cy $size $color }
        'refresh' { Draw-Refresh $g $cx $cy $size $color }
        'history' { Draw-History $g $cx $cy $size $color }
    }
}

# ============================================================
#  后端：日志 / 电源方案 / 显卡偏好 / 存储感知
# ============================================================