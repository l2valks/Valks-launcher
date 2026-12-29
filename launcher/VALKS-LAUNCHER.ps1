# VALKS FOREVER launcher UI (PowerShell/WinForms). Own code, MIT.
# Runtime patch/client files are downloaded from the VALKS server at run time;
# they are NOT part of this repository. Endpoints come from valks-config.json.

Add-Type -AssemblyName System.Windows.Forms
Add-Type -AssemblyName System.Drawing
[System.Windows.Forms.Application]::EnableVisualStyles()
try { Start-Transcript -Path (Join-Path $PSScriptRoot 'VALKS-LOG.txt') -Append -Force | Out-Null } catch {}
trap { try { $_ | Out-String | Add-Content (Join-Path $PSScriptRoot 'VALKS-LOG.txt') } catch {}; [System.Windows.Forms.MessageBox]::Show($_.Exception.Message,'VALKS GRESHKA'); break }


$script:Root = $PSScriptRoot
# If extracted next to the friend-test folder instead of inside it, step into it.
if (-not (Test-Path (Join-Path $script:Root 'VALKS-PROXY.ps1'))) {
    $nested = Join-Path $script:Root 'VALKS-FRIEND-TEST'
    if (Test-Path (Join-Path $nested 'VALKS-PROXY.ps1')) { $script:Root = $nested }
}
# Single instance: a second launcher must never start a second Guard/game.
$script:SingleMutex = New-Object System.Threading.Mutex($false, 'VALKS_FOREVER_LAUNCHER_SINGLE')
if (-not $script:SingleMutex.WaitOne(0)) { return }
$script:Config = @{}
try { $cfgPath = Join-Path $script:Root 'valks-config.json'; if (Test-Path $cfgPath) { (Get-Content $cfgPath -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $script:Config[$_.Name] = $_.Value } } } catch { }
$script:PlayStarted = $false
$script:Client = $null
$script:ProxyProcess = $null

$script:ClientConfig = Join-Path $script:Root 'VALKS-CLIENT.txt'
function Save-ClientPath([string]$Path) {
    try { Set-Content -Path $script:ClientConfig -Value $Path -Encoding ASCII -Force } catch { }
    try {
        $appDir = Join-Path $env:APPDATA 'VALKS'
        if (-not (Test-Path $appDir)) { New-Item -ItemType Directory -Path $appDir -Force | Out-Null }
        Set-Content -Path (Join-Path $appDir 'client-path.txt') -Value $Path -Encoding ASCII -Force
    } catch { }
}
function Test-ClientPath([string]$Path) {
    return ($Path -and (Test-Path (Join-Path $Path 'system\L2.exe')))
}
function Find-Client {
    # 1) Saved path from previous run - no manual selection ever.
    foreach ($cfg in @($script:ClientConfig, (Join-Path $env:APPDATA 'VALKS\client-path.txt'))) {
        try {
            if (Test-Path $cfg) {
                $saved = (Get-Content $cfg -TotalCount 1).Trim()
                if (Test-ClientPath $saved) { return $saved }
            }
        } catch { }
    }
    # 2) Known locations, host PC first.
    $candidates = @(
        'C:\L2Valks\Classic_Client\Classic_Interlude_Client_NA-110',
        (Join-Path $script:Root 'Client\Classic_Interlude_Client_NA-110'),
        (Join-Path $script:Root 'Client'),
        $script:Root,
        'C:\VALKS\Client\Classic_Interlude_Client_NA-110',
        'C:\VALKS\Client',
        'C:\Lineage II Classic',
        'C:\Games\Lineage II Classic',
        'C:\Games\Lineage2Classic',
        'D:\Games\Lineage2Classic',
        'D:\Lineage II Classic',
        'E:\Games\Lineage2Classic'
    )
    foreach ($c in $candidates) {
        if (Test-ClientPath $c) { Save-ClientPath $c; return $c }
    }
    # 3) Search inside C:\L2Valks automatically (host PC layout can change).
    if (Test-Path 'C:\L2Valks') {
        $exe = Get-ChildItem -Path 'C:\L2Valks' -Recurse -Filter 'L2.exe' -ErrorAction SilentlyContinue |
               Where-Object { $_.Directory.Name -eq 'system' } | Select-Object -First 1
        if ($exe) { $found = $exe.Directory.Parent.FullName; Save-ClientPath $found; return $found }
    }
    # 4) Shallow search of common game roots on C/D/E.
    foreach ($root in @('C:\Games','D:\Games','E:\Games','C:\VALKS','D:\VALKS')) {
        if (Test-Path $root) {
            $exe = Get-ChildItem -Path $root -Recurse -Depth 4 -Filter 'L2.exe' -ErrorAction SilentlyContinue |
                   Where-Object { $_.Directory.Name -eq 'system' } | Select-Object -First 1
            if ($exe) { $found = $exe.Directory.Parent.FullName; Save-ClientPath $found; return $found }
        }
    }
    return $null
}

function Test-Listening([int]$Port) {
    try {
        $props = [System.Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties()
        foreach ($ep in $props.GetActiveTcpListeners()) {
            if ($ep.Port -eq $Port) { return $true }
        }
    } catch { }
    return $false
}

# ---------- Window (V13 approved design) ----------
$form = New-Object System.Windows.Forms.Form
$form.Text = 'VALKS FOREVER'
$form.ClientSize = New-Object System.Drawing.Size(1280, 720)
$form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'None'
$form.MaximizeBox = $false
$form.BackColor = [System.Drawing.Color]::FromArgb(12, 8, 6)
$form.ForeColor = [System.Drawing.Color]::FromArgb(240, 220, 170)
$script:ValksCursor = $null
try {
    $curPath = Join-Path $script:Root 'VALKS-cursor.cur'
    if (Test-Path $curPath) { $script:ValksCursor = New-Object System.Windows.Forms.Cursor($curPath); $form.Cursor = $script:ValksCursor }
} catch { }
$script:DragOffset = $null
$form.Add_MouseDown({ if ($_.Button -eq 'Left') { $script:DragOffset = New-Object System.Drawing.Point($_.X, $_.Y) } })
$form.Add_MouseMove({ if ($script:DragOffset -and $_.Button -eq 'Left') { $form.Location = New-Object System.Drawing.Point(($form.Left + $_.X - $script:DragOffset.X), ($form.Top + $_.Y - $script:DragOffset.Y)) } })
$form.Add_MouseUp({ $script:DragOffset = $null })
try {
    $ico = Join-Path $script:Root 'VALKS.ico'
    if (Test-Path $ico) { $form.Icon = New-Object System.Drawing.Icon($ico) }
    $bg = Join-Path $script:Root 'VALKS-bg.jpg'
    if (Test-Path $bg) {
        $script:BgImage = New-Object System.Drawing.Bitmap($bg)
        $form.BackgroundImage = $script:BgImage
        $form.BackgroundImageLayout = 'Stretch'
    }
} catch { }

# ---------- Skin buttons: opaque slices of the approved image + hover glow ----------
# V14 used transparent panels at wrong coordinates (menu drifted ~50px, Mass PvP circle sat in the Auto zone).
# V15: each button is a PictureBox showing its exact slice of VALKS-bg.jpg at measured coordinates,
# clipped to the ornate shape, brightened on hover with a pulsing gold glow border. Clicks always land.
$script:GlowControls = New-Object System.Collections.ArrayList
$script:GlowTimer = New-Object System.Windows.Forms.Timer
$script:GlowTimer.Interval = 30
$script:GlowTimer.Add_Tick({
    $any = $false
    foreach ($c in $script:GlowControls) {
        $t = $c.Tag
        if ($t.Hover) {
            $t.Phase += 0.22
            $t.Glow = 0.72 + 0.28 * [Math]::Sin($t.Phase)
            $any = $true
            $c.Invalidate()
        } elseif ($t.Glow -gt 0) {
            $t.Glow = [Math]::Max(0, $t.Glow - 0.12)
            $any = $true
            $c.Invalidate()
        }
    }
    if (-not $any) { $script:GlowTimer.Stop() }
})
function Get-SkinSlice([int]$X, [int]$Y, [int]$W, [int]$H, [double]$Bright) {
    $bmp = New-Object System.Drawing.Bitmap($W, $H)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    if ($script:BgImage) {
        if ($Bright -eq 1.0) {
            $g.DrawImage($script:BgImage, (New-Object System.Drawing.Rectangle(0, 0, $W, $H)),
                         (New-Object System.Drawing.Rectangle($X, $Y, $W, $H)),
                         [System.Drawing.GraphicsUnit]::Pixel)
        } else {
            $cm = New-Object System.Drawing.Imaging.ColorMatrix
            $cm.Matrix00 = $Bright; $cm.Matrix11 = $Bright; $cm.Matrix22 = $Bright * 0.92
            $cm.Matrix33 = 1.0; $cm.Matrix44 = 1.0
            $ia = New-Object System.Drawing.Imaging.ImageAttributes
            $ia.SetColorMatrix($cm)
            $g.DrawImage($script:BgImage, (New-Object System.Drawing.Rectangle(0, 0, $W, $H)),
                         $X, $Y, $W, $H, [System.Drawing.GraphicsUnit]::Pixel, $ia)
            $ia.Dispose()
        }
    } else {
        $g.Clear([System.Drawing.Color]::FromArgb(24, 16, 10))
    }
    $g.Dispose()
    return $bmp
}
function Get-SkinSliceMasked([int]$X,[int]$Y,[int]$W,[int]$H,[double]$Bright,[string]$Shape) {
    # Hover brightens ONLY inside the ornate button shape. Corners stay the
    # exact background slice, so no yellowish rectangle with straight corners.
    $bmp = Get-SkinSlice $X $Y $W $H 1.0
    $brightBmp = Get-SkinSlice $X $Y $W $H $Bright
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $inset = if ($Shape -eq 'play') { 20 } else { 20 }
    $top = if ($Shape -eq 'play') { 10 } else { 3 }
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    $pts = @(
        (New-Object System.Drawing.Point($inset, $top)),
        (New-Object System.Drawing.Point(($W - $inset), $top)),
        (New-Object System.Drawing.Point(($W - 3), [int]($H / 2))),
        (New-Object System.Drawing.Point(($W - $inset), ($H - $top))),
        (New-Object System.Drawing.Point($inset, ($H - $top))),
        (New-Object System.Drawing.Point(3, [int]($H / 2)))
    )
    $path.AddPolygon($pts)
    $g.SetClip($path)
    $g.DrawImage($brightBmp, 0, 0, $W, $H)
    $g.ResetClip(); $path.Dispose(); $g.Dispose(); $brightBmp.Dispose()
    return $bmp
}
function New-SkinPath([int]$W, [int]$H, [string]$Shape) {
    $path = New-Object System.Drawing.Drawing2D.GraphicsPath
    if ($Shape -eq 'pointed') {
        $pts = @(
            (New-Object System.Drawing.Point(20, 3)),
            (New-Object System.Drawing.Point(($W - 20), 3)),
            (New-Object System.Drawing.Point(($W - 3), [int]($H / 2))),
            (New-Object System.Drawing.Point(($W - 20), ($H - 3))),
            (New-Object System.Drawing.Point(20, ($H - 3))),
            (New-Object System.Drawing.Point(3, [int]($H / 2)))
        )
        $path.AddPolygon($pts)
    } else {
        $r = [Math]::Min(14, [int]($H / 2) - 1)
        $path.AddArc(1, 1, ($r * 2), ($r * 2), 180, 90)
        $path.AddArc(($W - $r * 2 - 1), 1, ($r * 2), ($r * 2), 270, 90)
        $path.AddArc(($W - $r * 2 - 1), ($H - $r * 2 - 1), ($r * 2), ($r * 2), 0, 90)
        $path.AddArc(1, ($H - $r * 2 - 1), ($r * 2), ($r * 2), 90, 90)
        $path.CloseFigure()
    }
    return $path
}
function New-SkinButton([int]$X, [int]$Y, [int]$W, [int]$H, [string]$Shape, [string]$Kind) {
    $b = New-Object System.Windows.Forms.PictureBox
    $b.Location = New-Object System.Drawing.Point($X, $Y)
    $b.Size = New-Object System.Drawing.Size($W, $H)
    $b.SizeMode = 'StretchImage'
    if ($script:ValksCursor) { $b.Cursor = $script:ValksCursor } else { $b.Cursor = 'Hand' }
    $b.BackColor = [System.Drawing.Color]::FromArgb(12, 8, 6)
    $path = New-SkinPath $W $H $Shape
    # V19: NO Region clipping. The pointed polygon did not match the ornate baked
    # buttons and showed as a useless yellow figure around menu/PLAY. The slice
    # image itself is the button; hover only brightens it.
    $b.Tag = @{
        Kind = $Kind; Hover = $false; Glow = 0.0; Phase = 0.0; Path = $path
        Normal = (Get-SkinSlice $X $Y $W $H 1.0)
        HoverImg = (Get-SkinSliceMasked $X $Y $W $H $(if ($Kind -eq 'radio') { 1.0 } else { 1.28 }) $Shape)
        DownImg = (Get-SkinSliceMasked $X $Y $W $H $(if ($Kind -eq 'radio') { 1.0 } else { 1.45 }) $Shape)
        Selected = $false; CircleX = 17; CircleY = 16; Value = $null; Url = $null; Name = ''
    }
    $b.Image = $b.Tag.Normal
    $b.Add_MouseEnter({
        $this.Tag.Hover = $true
        $this.Image = $this.Tag.HoverImg
        $this.Invalidate()
    })
    $b.Add_MouseLeave({
        $this.Tag.Hover = $false
        $this.Image = $this.Tag.Normal
        $this.Invalidate()
    })
    $b.Add_MouseDown({ $this.Image = $this.Tag.DownImg })
    $b.Add_MouseUp({
        if ($this.Tag.Hover) { $this.Image = $this.Tag.HoverImg } else { $this.Image = $this.Tag.Normal }
    })
    $b.Add_Paint({
        param($sender, $e)
        $t = $sender.Tag
        $g = $e.Graphics
        $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
        if ($t.Kind -eq 'radio') {
            # Clean small radio only, same size as baked in the skin. No pill, no big gold shapes.
            $cx = $t.CircleX; $cy = $t.CircleY
            $fill = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(24, 16, 10))
            $g.FillEllipse($fill, ($cx - 11), ($cy - 11), 22, 22)
            $fill.Dispose()
            $ringColor = if ($t.Hover -or $t.Selected) { [System.Drawing.Color]::FromArgb(255, 215, 120) } else { [System.Drawing.Color]::FromArgb(190, 165, 105) }
            $ring = New-Object System.Drawing.Pen($ringColor, 1.5)
            $g.DrawEllipse($ring, ($cx - 7), ($cy - 7), 14, 14)
            $ring.Dispose()
            if ($t.Selected) {
                $dotBrush = New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255, 215, 90))
                $g.FillEllipse($dotBrush, ($cx - 3), ($cy - 3), 6, 6)
                $dotBrush.Dispose()
            }
        }
        # V24: menu/PLAY artwork is baked into VALKS-bg.jpg; slice image IS the ornate button.
    })
    $form.Controls.Add($b)
    $b.BringToFront()
    [void]$script:GlowControls.Add($b)
    return $b
}

# ---------- Left menu: ornate baked buttons, measured coordinates ----------
$script:SiteUrl = if ($script:Config['siteUrl']) { [string]$script:Config['siteUrl'] } else { 'https://example.com/' }
function New-MenuButton([string]$Text, [int]$Y, [string]$Url) {
    $b = New-SkinButton 14 $Y 242 54 'pointed' 'menu'
    $b.Tag.Url = $Url
    $b.Tag.Name = $Text
    $b.AccessibleName = $Text
    $b.Add_Click({
        if ($this.Tag.Name -eq 'Update') {
            $script:Client = Find-Client
            if ($script:Client) { $progress.Visible=$true; $progress.Value=100; Set-Status 'Up to date - press PLAY' }
            else { Set-Status 'Clientat lipsva - pri PLAY shte se svali avtomatichno (11.6 GB).' }
        } elseif ($this.Tag.Url) { Start-Process $this.Tag.Url }
        else { Set-Status 'Skoro! Sledete novinite v Discord / saita.' }
    })
    return $b
}
[void](New-MenuButton 'Website'  36  $script:SiteUrl)
[void](New-MenuButton 'Register' 101 $script:SiteUrl)
[void](New-MenuButton 'Discord'  166 $null)
[void](New-MenuButton 'Vote'     231 $null)
[void](New-MenuButton 'Ranking'  296 $script:SiteUrl)
[void](New-MenuButton 'Update'   361 $null)

# Logo, subtitle and Global News panel are baked into the approved skin (VALKS-bg.jpg).

# ---------- Progress / Status ----------
# Ornate VALKS progress: pointed gold frame, lava fill, diamonds, percent.
$progress = New-Object System.Windows.Forms.PictureBox
$progress.Location = New-Object System.Drawing.Point(18, 658)
$progress.Size = New-Object System.Drawing.Size(904, 26)
$progress.Image = Get-SkinSlice 18 658 904 26 1.0
$progress.Tag = @{ Value = 0 }
$progress | Add-Member -MemberType ScriptProperty -Name Value -Value { $this.Tag.Value } -SecondValue { param($v) $this.Tag.Value = [Math]::Max(0,[Math]::Min(100,[int]$v)); $this.Invalidate() }
$progress.Visible = $false
$progress.Add_Paint({
    param($sender,$e); $g=$e.Graphics; $g.SmoothingMode='AntiAlias'
    $W=$sender.Width; $H=$sender.Height; $val=$sender.Tag.Value
    $path=New-Object System.Drawing.Drawing2D.GraphicsPath
    $pts=@((New-Object System.Drawing.Point(16,3)),(New-Object System.Drawing.Point(($W-16),3)),(New-Object System.Drawing.Point(($W-3),[int]($H/2))),(New-Object System.Drawing.Point(($W-16),($H-3))),(New-Object System.Drawing.Point(16,($H-3))),(New-Object System.Drawing.Point(3,[int]($H/2))))
    $path.AddPolygon($pts)
    $track=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(215,18,10,6))
    $g.FillPath($track,$path); $track.Dispose()
    if($val -gt 0){
        $fw=[int](($W-14)*$val/100)
        $g.SetClip($path)
        $rect=New-Object System.Drawing.Rectangle(7,5,$fw,($H-10))
        $grad=New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect,[System.Drawing.Color]::FromArgb(255,255,90,20),[System.Drawing.Color]::FromArgb(255,255,215,90),0)
        $g.FillRectangle($grad,$rect); $grad.Dispose()
        $shine=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(90,255,255,230))
        $g.FillRectangle($shine,7,6,$fw,5); $shine.Dispose()
        $g.ResetClip()
    }
    $pen=New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255,220,150),2)
    $g.DrawPath($pen,$path); $pen.Dispose(); $path.Dispose()
    foreach($dx in @(14,($W-14))){
        $dia=@((New-Object System.Drawing.Point($dx,7)),(New-Object System.Drawing.Point(($dx+6),[int]($H/2))),(New-Object System.Drawing.Point($dx,($H-7))),(New-Object System.Drawing.Point(($dx-6),[int]($H/2))))
        $db=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255,255,215,90))
        $g.FillPolygon($db,$dia); $db.Dispose()
    }
    $font=New-Object System.Drawing.Font('Georgia',11,[System.Drawing.FontStyle]::Bold)
    $tb=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255,255,240,200))
    $sf=New-Object System.Drawing.StringFormat; $sf.Alignment='Center'; $sf.LineAlignment='Center'
    $g.DrawString("$val%",$font,$tb,(New-Object System.Drawing.RectangleF(0,0,$W,$H)),$sf)
    $font.Dispose();$tb.Dispose();$sf.Dispose()
})
$form.Controls.Add($progress)
$status = New-Object System.Windows.Forms.Label
$status.Font = New-Object System.Drawing.Font('Segoe UI', 10, [System.Drawing.FontStyle]::Bold)
$status.ForeColor = [System.Drawing.Color]::FromArgb(160, 230, 160)
$status.TextAlign = 'MiddleLeft'
$status.Location = New-Object System.Drawing.Point(20, 686)
$status.Size = New-Object System.Drawing.Size(900, 24)
$status.BackColor = [System.Drawing.Color]::Transparent
$form.Controls.Add($status)
# PROTECTED BY VALKS GUARD is baked into the skin.

function Set-Status([string]$Text, [bool]$IsError = $false) {
    $status.Text = $Text
    if ($IsError) { $status.ForeColor = [System.Drawing.Color]::FromArgb(255, 110, 90) }
    else { $status.ForeColor = [System.Drawing.Color]::FromArgb(140, 220, 140) }
    $status.Refresh()
    [System.Windows.Forms.Application]::DoEvents()
}


# ---------- Graphics profiles ----------
# Auto = hardware test on first PLAY (RAM/CPU/GPU). MassPvP = sieges/epic bosses (100 rendered chars, aligned with client GRAPHICS.bat masspvp preset; that file is NOT touched).
$script:Profile = 'Auto'
$script:FpsLimit = 60
# GRAPHICS / FPS options are baked into the skin; V15 skin-slice radio buttons at measured
# coordinates (circle + text), redrawn selection circle, hover glow, status feedback on click.

# ---------- Bottom controls: ONE clean panel, single circles, no figures/double rings ----------
$script:BottomPanel = New-Object System.Windows.Forms.PictureBox
$script:BottomPanel.Location = New-Object System.Drawing.Point(16, 552)
$script:BottomPanel.Size = New-Object System.Drawing.Size(560, 104)
$script:BottomPanel.Image = Get-SkinSlice 16 552 560 104 1.0
if ($script:ValksCursor) { $script:BottomPanel.Cursor = $script:ValksCursor }
$script:BottomHover = ''
$script:BottomItems = @(
    @{ X=126; Y=18; W=158; Group='Profile'; Value='Auto';    Label='Auto (balanced)' },
    @{ X=290; Y=18; W=122; Group='Profile'; Value='MassPvP'; Label='Mass PvP' },
    @{ X=418; Y=18; W=100;  Group='Profile'; Value='Quality'; Label='Quality' },
    @{ X=126; Y=58; W=64;  Group='Fps'; Value=60;  Label='60' },
    @{ X=196; Y=58; W=80;  Group='Fps'; Value=144; Label='144' },
    @{ X=282; Y=58; W=80;  Group='Fps'; Value=0;   Label='Max' }
)
$script:BottomPanel.Add_Paint({
    param($sender,$e)
    $g=$e.Graphics; $g.SmoothingMode='AntiAlias'
    # Ornate frame matching the menu buttons: pointed ends, corner diamonds,
    # translucent dark fill only inside the frame (no straight rectangle).
    $W=$sender.Width; $H=$sender.Height
    $frame=New-Object System.Drawing.Drawing2D.GraphicsPath
    $fpts=@((New-Object System.Drawing.Point(18,3)),(New-Object System.Drawing.Point(($W-18),3)),(New-Object System.Drawing.Point(($W-3),[int]($H/2))),(New-Object System.Drawing.Point(($W-18),($H-3))),(New-Object System.Drawing.Point(18,($H-3))),(New-Object System.Drawing.Point(3,[int]($H/2))))
    $frame.AddPolygon($fpts)
    $fill=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(165,16,9,5))
    $g.FillPath($fill,$frame); $fill.Dispose()
    $pen=New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255,205,160,80),1.8)
    $g.DrawPath($pen,$frame); $pen.Dispose(); $frame.Dispose()
    $gold=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255,230,190,110))
    $fontB=New-Object System.Drawing.Font('Georgia',10,[System.Drawing.FontStyle]::Bold)
    $font=New-Object System.Drawing.Font('Segoe UI',9,[System.Drawing.FontStyle]::Bold)
    $g.DrawString('GRAPHICS',$fontB,$gold,14,16)
    $g.DrawString('FPS LIMIT',$fontB,$gold,14,56)
    foreach($it in $script:BottomItems){
        $sel = if($it.Group -eq 'Profile'){ $script:Profile -eq $it.Value } else { $script:FpsLimit -eq $it.Value }
        $hov = ($script:BottomHover -eq "$($it.Group):$($it.Value)")
        # Mini ornate chip like the left menu buttons.
        $chip=New-Object System.Drawing.Drawing2D.GraphicsPath
        $cx0=$it.X; $cy0=$it.Y-2; $cw=$it.W; $ch=26
        $cpts=@((New-Object System.Drawing.Point(($cx0+12),$cy0)),(New-Object System.Drawing.Point(($cx0+$cw-12),$cy0)),(New-Object System.Drawing.Point(($cx0+$cw-2),($cy0+13))),(New-Object System.Drawing.Point(($cx0+$cw-12),($cy0+$ch))),(New-Object System.Drawing.Point(($cx0+12),($cy0+$ch))),(New-Object System.Drawing.Point(($cx0+2),($cy0+13))))
        $chip.AddPolygon($cpts)
        if($sel){
            $rect=New-Object System.Drawing.Rectangle($cx0,$cy0,$cw,$ch)
            $grad=New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect,[System.Drawing.Color]::FromArgb(255,255,190,70),[System.Drawing.Color]::FromArgb(255,190,110,25),90)
            $g.FillPath($grad,$chip); $grad.Dispose()
        } else {
            $cb=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb($(if($hov){200}else{150}),24,14,7))
            $g.FillPath($cb,$chip); $cb.Dispose()
        }
        $borderC = if($sel -or $hov){[System.Drawing.Color]::FromArgb(255,255,225,140)}else{[System.Drawing.Color]::FromArgb(220,190,130,70)}
        $bp=New-Object System.Drawing.Pen($borderC,1.5); $g.DrawPath($bp,$chip); $bp.Dispose(); $chip.Dispose()
        $textC = if($sel){[System.Drawing.Color]::FromArgb(255,40,20,5)}else{[System.Drawing.Color]::FromArgb(255,250,238,210)}
        $tb=New-Object System.Drawing.SolidBrush($textC)
        $sf=New-Object System.Drawing.StringFormat; $sf.Alignment='Center'; $sf.LineAlignment='Center'
        $g.DrawString($it.Label,$font,$tb,(New-Object System.Drawing.RectangleF($cx0,$cy0,$cw,$ch)),$sf)
        $tb.Dispose(); $sf.Dispose()
    }
    $gold.Dispose();$fontB.Dispose();$font.Dispose()
})
$script:BottomPanel.Add_MouseMove({
    $h=''
    foreach($it in $script:BottomItems){ if($_.X -ge $it.X -and $_.X -lt ($it.X+$it.W) -and $_.Y -ge $it.Y -and $_.Y -lt ($it.Y+28)){ $h="$($it.Group):$($it.Value)" } }
    if($h -ne $script:BottomHover){ $script:BottomHover=$h; $script:BottomPanel.Invalidate() }
})
$script:BottomPanel.Add_MouseLeave({ $script:BottomHover=''; $script:BottomPanel.Invalidate() })
$script:BottomPanel.Add_Click({
    $mx=[System.Windows.Forms.Cursor]::Position.X; $my=[System.Windows.Forms.Cursor]::Position.Y
    $pt=$script:BottomPanel.PointToClient([System.Drawing.Point]::new($mx,$my))
    foreach($it in $script:BottomItems){
        if($pt.X -ge $it.X -and $pt.X -lt ($it.X+$it.W) -and $pt.Y -ge $it.Y -and $pt.Y -lt ($it.Y+28)){
            if($it.Group -eq 'Profile'){ $script:Profile=[string]$it.Value; Set-Status "Grafika: $($it.Label)" }
            else { $script:FpsLimit=[int]$it.Value; Set-Status "FPS limit: $($it.Label)" }
            $script:BottomPanel.Invalidate()
        }
    }
})
$form.Controls.Add($script:BottomPanel); $script:BottomPanel.BringToFront()

# ---------- Global News RIGHT, interactive 3 latest ----------
$script:NewsItems = @(
    @{ Title='Valakas Raid Now Live!'; Date='Latest'; Url=$script:SiteUrl },
    @{ Title='PvP x999 - Lv.80 - No Wipe'; Date='VALKS FOREVER'; Url=$script:SiteUrl },
    @{ Title='Ranking, Clans and Events'; Date='See the website'; Url=$script:SiteUrl }
)
$script:NewsPanel = New-Object System.Windows.Forms.PictureBox
$script:NewsPanel.Location = New-Object System.Drawing.Point(884, 164)
$script:NewsPanel.Size = New-Object System.Drawing.Size(380, 262)
$script:NewsPanel.Image = Get-SkinSlice 884 164 380 262 0.55
if ($script:ValksCursor) { $script:NewsPanel.Cursor = $script:ValksCursor }
$script:NewsHover = -1
$script:NewsPanel.Add_Paint({
    param($sender,$e)
    $g=$e.Graphics; $g.SmoothingMode='AntiAlias'
    $gold=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(255,220,150))
    $white=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(250,240,220))
    $muted=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(210,195,170))
    $fT=New-Object System.Drawing.Font('Georgia',15,[System.Drawing.FontStyle]::Bold)
    $fN=New-Object System.Drawing.Font('Segoe UI',11,[System.Drawing.FontStyle]::Bold)
    $fD=New-Object System.Drawing.Font('Segoe UI',9)
    $npen=New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(255,205,160,80),1.8)
    $g.DrawRectangle($npen,3,3,373,255)
    $npen2=New-Object System.Drawing.Pen([System.Drawing.Color]::FromArgb(160,160,120,60),1)
    $g.DrawRectangle($npen2,8,8,363,245)
    $npen.Dispose(); $npen2.Dispose()
    $g.DrawString('Global News & Notices',$fT,$gold,18,14)
    for($i=0;$i -lt 3;$i++){
        $y=58+$i*64
        if($script:NewsHover -eq $i){
            $hl=New-Object System.Drawing.SolidBrush([System.Drawing.Color]::FromArgb(70,255,200,90))
            $hp=New-Object System.Drawing.Drawing2D.GraphicsPath
            $hpts=@((New-Object System.Drawing.Point(24,($y-6))),(New-Object System.Drawing.Point(356,($y-6))),(New-Object System.Drawing.Point(370,($y+22))),(New-Object System.Drawing.Point(356,($y+50))),(New-Object System.Drawing.Point(24,($y+50))),(New-Object System.Drawing.Point(10,($y+22))))
            $hp.AddPolygon($hpts); $g.FillPath($hl,$hp); $hp.Dispose(); $hl.Dispose()
        }
        $g.DrawString($script:NewsItems[$i].Title,$fN,$white,18,$y)
        $g.DrawString($script:NewsItems[$i].Date,$fD,$muted,18,($y+24))
    }
    $gold.Dispose();$white.Dispose();$muted.Dispose();$fT.Dispose();$fN.Dispose();$fD.Dispose()
})
$script:NewsPanel.Add_MouseMove({
    $idx=-1
    for($i=0;$i -lt 3;$i++){ $y=58+$i*64; if($_.Y -ge ($y-6) -and $_.Y -lt ($y+50)){ $idx=$i } }
    if($idx -ne $script:NewsHover){ $script:NewsHover=$idx; $script:NewsPanel.Invalidate() }
})
$script:NewsPanel.Add_MouseLeave({ $script:NewsHover=-1; $script:NewsPanel.Invalidate() })
$script:NewsPanel.Add_Click({
    if($script:NewsHover -ge 0){ Start-Process $script:NewsItems[$script:NewsHover].Url }
})
$form.Controls.Add($script:NewsPanel); $script:NewsPanel.BringToFront()

# ---------- Custom minimize / close top-right ----------
function New-WindowButton([int]$X,[string]$Glyph,[bool]$IsClose){
    $b=New-Object System.Windows.Forms.PictureBox
    $b.Location=New-Object System.Drawing.Point($X,10); $b.Size=New-Object System.Drawing.Size(44,36)
    $b.Image=Get-SkinSlice $X 10 44 36 1.0
    if($script:ValksCursor){$b.Cursor=$script:ValksCursor}
    $b.Tag=@{Glyph=$Glyph;IsClose=$IsClose;Hover=$false}
    $b.Add_MouseEnter({$this.Tag.Hover=$true;$this.Invalidate()})
    $b.Add_MouseLeave({$this.Tag.Hover=$false;$this.Invalidate()})
    $b.Add_Paint({
        param($sender,$e); $g=$e.Graphics; $g.SmoothingMode='AntiAlias'
        $col=if($sender.Tag.Hover -and $sender.Tag.IsClose){[System.Drawing.Color]::FromArgb(255,90,70)}elseif($sender.Tag.Hover){[System.Drawing.Color]::FromArgb(255,230,140)}else{[System.Drawing.Color]::FromArgb(230,205,150)}
        $pen=New-Object System.Drawing.Pen($col,2.5)
        if($sender.Tag.IsClose){ $g.DrawLine($pen,15,11,29,25); $g.DrawLine($pen,29,11,15,25) }
        else { $g.DrawLine($pen,14,22,30,22) }
        $pen.Dispose()
    })
    if($IsClose){ $b.Add_Click({ $form.Close() }) } else { $b.Add_Click({ $form.WindowState='Minimized' }) }
    $form.Controls.Add($b); $b.BringToFront(); return $b
}
[void](New-WindowButton 1172 '-' $false)
[void](New-WindowButton 1224 'X' $true)

function Get-AutoProfile {
    try {
        $ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
        $cores = (Get-CimInstance Win32_Processor | Measure-Object -Property NumberOfLogicalProcessors -Sum).Sum
        $gpu = Get-CimInstance Win32_VideoController | Sort-Object AdapterRAM -Descending | Select-Object -First 1
        $vramGB = if ($gpu.AdapterRAM) { [math]::Round($gpu.AdapterRAM / 1GB, 1) } else { 0 }
        $integrated = ($gpu.Name -match 'Intel.*(UHD|HD Graphics|Iris)|AMD Radeon\(TM\) Graphics|Vega')
        $score = 0
        if ($ramGB -ge 16) { $score += 2 } elseif ($ramGB -ge 8) { $score += 1 }
        if ($cores -ge 8) { $score += 2 } elseif ($cores -ge 4) { $score += 1 }
        if (-not $integrated -and $vramGB -ge 4) { $score += 2 } elseif (-not $integrated) { $score += 1 }
        $chosen = if ($score -ge 5) { 'Quality' } elseif ($score -ge 3) { 'Balanced' } else { 'Performance' }
        $stateFile = Join-Path $script:Root 'VALKS-AUTO-STATE.txt'
        if (Test-Path $stateFile) {
            $state = Get-Content $stateFile -Raw
            if ($state -match 'downgrade=1') {
                $ladder = @('Quality','Balanced','Performance','MassPvP')
                $idx = [array]::IndexOf($ladder, $chosen)
                if ($idx -ge 0 -and $idx -lt 3) { $chosen = $ladder[$idx + 1] }
                Set-Status "Auto: predishnata sesiya beshe natovarena (talpa) -> po-lek profil $chosen"
                return $chosen
            }
        }
        Set-Status "Auto test: RAM ${ramGB}GB, CPU $cores nishki, GPU $($gpu.Name) -> $chosen"
        return $chosen
    } catch { return 'Balanced' }
}
function Apply-FpsLimit([string]$ClientPath, [int]$Limit) {
    # Respect existing dxvk.conf (other AI): preserve every line, only manage our marked maxFrameRate line, backup first.
    $conf = Join-Path $ClientPath 'system\dxvk.conf'
    if (-not (Test-Path $conf)) { return }
    $lines = @(Get-Content $conf)
    $kept = @($lines | Where-Object { $_ -notmatch '^\s*dxvk\.maxFrameRate\s*=' -and $_ -notmatch 'VALKS FPS limiter' })
    if ($Limit -gt 0) { $kept += '# VALKS FPS limiter (launcher choice)'; $kept += "dxvk.maxFrameRate = $Limit" }
    Copy-Item $conf "$conf.bak-valks" -Force
    Set-Content -Path $conf -Value $kept -Encoding ASCII
}
function Apply-Profile([string]$ClientPath, [string]$ProfileName) {
    $src = Join-Path $script:Root ("profiles\$ProfileName.ini")
    $dst = Join-Path $ClientPath 'system\Option.ini'
    if (-not (Test-Path $src)) { return }
    if (-not (Test-Path $dst)) { Copy-Item $src $dst -Force; return }
    Copy-Item $dst "$dst.bak-valks" -Force
    $lines = [System.Collections.ArrayList]@(Get-Content $dst)
    $section = ''
    foreach ($raw in (Get-Content $src)) {
        $line = $raw.Trim()
        if ($line -match '^\[(.+)\]$') { $section = $matches[1]; continue }
        if ($line -match '^([^=]+)=(.*)$') {
            $key = $matches[1].Trim(); $val = $matches[2].Trim()
            $cur = ''; $found = -1; $secEnd = -1
            for ($i = 0; $i -lt $lines.Count; $i++) {
                if ($lines[$i] -match '^\s*\[(.+)\]\s*$') {
                    if ($cur -eq $section -and $secEnd -lt 0) { $secEnd = $i }
                    $cur = $matches[1]
                } elseif ($cur -eq $section -and $lines[$i] -match "^\s*$([regex]::Escape($key))\s*=") { $found = $i; break }
            }
            if ($found -ge 0) { $lines[$found] = "$key=$val" }
            elseif ($secEnd -ge 0) { $lines.Insert($secEnd, "$key=$val") }
            else { [void]$lines.Add("[$section]"); [void]$lines.Add("$key=$val") }
        }
    }
    Set-Content -Path $dst -Value $lines -Encoding ASCII
}

# ---------- PLAY: skin-slice button over the ornate baked PLAY, hover glow ----------
$play = New-SkinButton 950 556 312 144 'play' 'play'
$play.AccessibleName = 'PLAY'

# No manual client selection: Find-Client auto-detects and saves the path (VALKS-CLIENT.txt).

# ---------- Initial status ----------
$script:Client = Find-Client
if (-not (Test-Path (Join-Path $script:Root 'VALKS-PROXY.ps1'))) {
    Set-Status 'GRESHKA: lipsva VALKS-PROXY.ps1 do launchera!' $true
    $play.Enabled = $false
} elseif ($script:Client) {
    Save-ClientPath $script:Client
    $progress.Visible = $true; $progress.Value = 100
    Set-Status 'Up to date - press PLAY'
} else {
    Set-Status 'Clientat lipsva - pri PLAY shte se svali avtomatichno (11.6 GB).'
}


# ---------- Client download (endpoint from valks-config.json) ----------
$script:SwissApi = [string]$script:Config['clientDownloadApi']
$script:ClientZipBytes = 12460285188

function Download-Client {
    $progress.Visible = $true
    # V21: ordinary writable folder, no admin. If launcher was unzipped into
    # Program Files/Windows, download the client under the user profile instead.
    $baseDir = $script:Root
    if ($baseDir -match '^(?i)[A-Z]:\\(Program Files( \(x86\))?|Windows)\\') {
        $baseDir = Join-Path $env:USERPROFILE 'VALKS'
        if (-not (Test-Path $baseDir)) { New-Item -ItemType Directory -Path $baseDir -Force | Out-Null }
    }
    $destDir = Join-Path $baseDir 'Client'
    $zip = Join-Path $baseDir 'Classic_Interlude_Client_NA-110.zip'
    $drive = Get-PSDrive -Name ([System.IO.Path]::GetPathRoot($baseDir).Substring(0,1)) -ErrorAction SilentlyContinue
    if ($drive -and $drive.Free -lt 35GB) { throw 'Nyama dostatuchno svobodno myasto (tryabvat ~35 GB).' }
    if (-not (Test-Path $zip) -or (Get-Item $zip).Length -lt $script:ClientZipBytes) {
        Set-Status 'Svalyam clienta (11.6 GB)... ne zatvaryai launchera!'
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $resp = Invoke-RestMethod -Uri $script:SwissApi -Method Get
        $url = $resp.data.url
        if (-not $url) { throw 'Client download linkat e iztekal ili ne raboti (valks-config.json).' }
        $req = [System.Net.HttpWebRequest]::Create($url)
        $req.Timeout = 60000; $req.ReadWriteTimeout = 300000
        $webResp = $req.GetResponse()
        $total = $webResp.ContentLength
        if ($total -le 0) { $total = $script:ClientZipBytes }
        $in = $webResp.GetResponseStream()
        $out = [System.IO.File]::Create($zip)
        $buf = New-Object byte[] 1048576
        $done = [long]0; $lastPct = -1; $sw = [System.Diagnostics.Stopwatch]::StartNew()
        try {
            while (($n = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                $out.Write($buf, 0, $n); $done += $n
                $pct = [int](100 * $done / $total)
                if ($pct -ne $lastPct) {
                    $lastPct = $pct; $progress.Value = [Math]::Min(100, $pct)
                    $mbps = if ($sw.Elapsed.TotalSeconds -gt 0) { ($done/1MB)/$sw.Elapsed.TotalSeconds } else { 0 }
                    Set-Status ("Svalyam clienta: {0}%  ({1:N1} / {2:N1} GB, {3:N1} MB/s)" -f $pct, ($done/1GB), ($total/1GB), $mbps)
                }
            }
        } finally { $out.Close(); $in.Close(); $webResp.Close() }
    }
    $progress.Value = 100
    Set-Status 'Download 100% - razarhiviram clienta...'
    if (-not (Test-Path $destDir)) { New-Item -ItemType Directory -Path $destDir | Out-Null }
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if (Test-Path $tar) {
        $p = Start-Process $tar -ArgumentList @('-xf', "`"$zip`"", '-C', "`"$destDir`"") -PassThru -WindowStyle Hidden
        while (-not $p.HasExited) { Start-Sleep -Milliseconds 500; [System.Windows.Forms.Application]::DoEvents() }
        if ($p.ExitCode -ne 0) { throw 'Razarhiviraneto se provali.' }
    } else {
        Expand-Archive -Path $zip -DestinationPath $destDir -Force
    }
    $exe = Get-ChildItem -Path $destDir -Recurse -Filter 'L2.exe' -ErrorAction SilentlyContinue |
           Where-Object { $_.Directory.Name -eq 'system' } | Select-Object -First 1
    if (-not $exe) { throw 'Clientat e svalen, no system\L2.exe ne e nameren.' }
    $progress.Visible = $true; $progress.Value = 100; Set-Status 'Up to date - press PLAY'
    return $exe.Directory.Parent.FullName
}


# ---------- Unblock (no Windows security warning) + VALKS GUARD splash ----------
function Unblock-ValksFiles([string]$ClientPath) {
    # Remove Mark-of-the-Web so Windows does not show the security warning for game/guard/launcher.
    $targets = @()
    $targets += Get-ChildItem $script:Root -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in '.ps1', '.bat', '.exe', '.dll' }
    $targets += Get-ChildItem (Join-Path $script:Root 'system') -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in '.exe', '.dll' }
    if ($ClientPath) {
        $targets += Get-ChildItem (Join-Path $ClientPath 'system') -File -ErrorAction SilentlyContinue |
            Where-Object { $_.Extension -in '.exe', '.dll' }
    }
    foreach ($f in $targets) {
        try { if ($f.IsReadOnly) { $f.IsReadOnly = $false } } catch { }
        try { Remove-Item -LiteralPath $f.FullName -Stream Zone.Identifier -Force -ErrorAction SilentlyContinue } catch { }
        try { Unblock-File -LiteralPath $f.FullName -ErrorAction SilentlyContinue } catch { }
    }
}
$script:Splash = $null
function Show-GuardSplash {
    try {
        Close-GuardSplash
        # Load splash ONLY from launcher folder, into memory. Never FromFile on the client
        # splash: that locks valksguard_splash.jpg and the patch copy then fails / PLAY stops.
        $img = Join-Path $script:Root 'system\valksguard_splash.jpg'
        if (-not (Test-Path $img)) { return }
        $bytes = [System.IO.File]::ReadAllBytes($img)
        $ms = New-Object System.IO.MemoryStream(,$bytes)
        $splashBmp = New-Object System.Drawing.Bitmap($ms)
        $ms.Dispose()
        $sp = New-Object System.Windows.Forms.Form
        $sp.FormBorderStyle = 'None'
        $sp.StartPosition = 'CenterScreen'
        $sp.ClientSize = New-Object System.Drawing.Size(520, 369)
        $sp.TopMost = $true
        $sp.ShowInTaskbar = $false
        $sp.BackColor = [System.Drawing.Color]::Black
        $sp.Opacity = 0
        $pic = New-Object System.Windows.Forms.PictureBox
        $pic.Dock = 'Fill'
        $pic.SizeMode = 'StretchImage'
        $pic.Image = $splashBmp
        $sp.Controls.Add($pic)
        $script:Splash = $sp
        $sp.Show()
        for ($i = 1; $i -le 10; $i++) {
            $sp.Opacity = $i / 10
            $sp.Refresh()
            [System.Windows.Forms.Application]::DoEvents()
            Start-Sleep -Milliseconds 30
        }
        $sp.Refresh()
        [System.Windows.Forms.Application]::DoEvents()
    } catch { }
}
function Close-GuardSplash {
    try {
        if ($script:Splash) { $script:Splash.Close(); $script:Splash.Dispose(); $script:Splash = $null }
    } catch { $script:Splash = $null }
}


function Show-LogoSplash {
    try {
        Close-GuardSplash
        $img = Join-Path $script:Root 'VALKS-logo-loading.png'
        if (-not (Test-Path $img)) { return }
        # True transparent background: layered window (UpdateLayeredWindow) with the
        # alpha PNG - no black rectangle behind the logo.
        if (-not ('ValksLayered' -as [type])) {
            Add-Type -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public static class ValksLayered {
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X; public int Y; }
    [StructLayout(LayoutKind.Sequential)] public struct SIZE { public int cx; public int cy; }
    [StructLayout(LayoutKind.Sequential, Pack=1)] public struct BLENDFUNCTION { public byte BlendOp; public byte BlendFlags; public byte SourceConstantAlpha; public byte AlphaFormat; }
    [DllImport("user32.dll", SetLastError=true)] static extern bool UpdateLayeredWindow(IntPtr hwnd, IntPtr hdcDst, ref POINT pptDst, ref SIZE psize, IntPtr hdcSrc, ref POINT pptSrc, int crKey, ref BLENDFUNCTION pblend, int dwFlags);
    [DllImport("gdi32.dll", SetLastError=true)] static extern IntPtr CreateCompatibleDC(IntPtr hdc);
    [DllImport("gdi32.dll", SetLastError=true)] static extern bool DeleteDC(IntPtr hdc);
    [DllImport("gdi32.dll", SetLastError=true)] static extern IntPtr SelectObject(IntPtr hdc, IntPtr hgdiobj);
    [DllImport("gdi32.dll", SetLastError=true)] static extern bool DeleteObject(IntPtr hObject);
    [DllImport("user32.dll", SetLastError=true)] static extern IntPtr GetDC(IntPtr hWnd);
    [DllImport("user32.dll", SetLastError=true)] static extern int ReleaseDC(IntPtr hWnd, IntPtr hDC);
    [DllImport("user32.dll", SetLastError=true)] static extern int GetWindowLong(IntPtr hWnd, int nIndex);
    [DllImport("user32.dll", SetLastError=true)] static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);
    public static void Apply(Form form, Bitmap bmp) {
        int ex = GetWindowLong(form.Handle, -20);
        SetWindowLong(form.Handle, -20, ex | 0x80000);
        IntPtr screenDc = GetDC(IntPtr.Zero);
        IntPtr memDc = CreateCompatibleDC(screenDc);
        IntPtr hBitmap = bmp.GetHbitmap(Color.FromArgb(0));
        IntPtr old = SelectObject(memDc, hBitmap);
        SIZE size = new SIZE { cx = bmp.Width, cy = bmp.Height };
        POINT src = new POINT { X = 0, Y = 0 };
        POINT dst = new POINT { X = form.Left, Y = form.Top };
        BLENDFUNCTION blend = new BLENDFUNCTION { BlendOp = 0, BlendFlags = 0, SourceConstantAlpha = 255, AlphaFormat = 1 };
        UpdateLayeredWindow(form.Handle, screenDc, ref dst, ref size, memDc, ref src, 0, ref blend, 2);
        SelectObject(memDc, old);
        DeleteObject(hBitmap);
        DeleteDC(memDc);
        ReleaseDC(IntPtr.Zero, screenDc);
    }
}
"@ -ReferencedAssemblies System.Drawing, System.Windows.Forms
        }
        $bytes=[System.IO.File]::ReadAllBytes($img); $ms=New-Object System.IO.MemoryStream(,$bytes)
        $src=New-Object System.Drawing.Bitmap($ms); $ms.Dispose()
        $w=640; $h=[int]($src.Height * $w / $src.Width)
        $bmp=New-Object System.Drawing.Bitmap($w,$h,[System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
        $g=[System.Drawing.Graphics]::FromImage($bmp)
        $g.CompositingMode=[System.Drawing.Drawing2D.CompositingMode]::SourceCopy
        $g.InterpolationMode=[System.Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.DrawImage($src,0,0,$w,$h); $g.Dispose(); $src.Dispose()
        $sp=New-Object System.Windows.Forms.Form
        $sp.FormBorderStyle='None'; $sp.StartPosition='CenterScreen'
        $sp.ClientSize=New-Object System.Drawing.Size($w,$h); $sp.TopMost=$true; $sp.ShowInTaskbar=$false
        $script:Splash=$sp; $sp.Show()
        [ValksLayered]::Apply($sp,$bmp)
        $sp.Refresh()
        [System.Windows.Forms.Application]::DoEvents()
    } catch { }
}
function Start-ValksProcess([string]$Exe,[string]$WorkDir){
    # Truly no Windows "Open File - Security Warning": that dialog is shown by the
    # Windows shell (ShellExecute), never by CreateProcess. Start-Process goes through
    # the shell, so use ProcessStartInfo with UseShellExecute=$false instead.
    try { Remove-Item -LiteralPath $Exe -Stream Zone.Identifier -Force -ErrorAction SilentlyContinue } catch { }
    try { Unblock-File -LiteralPath $Exe -ErrorAction SilentlyContinue } catch { }
    # Keep this set for the whole launcher session: ValksGuard inherits it, so when the
    # Guard itself shell-launches L2.exe, Windows skips the zone check there too.
    $env:SEE_MASK_NOZONECHECKS='1'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    $psi.WorkingDirectory = $WorkDir
    $psi.UseShellExecute = $false
    # V21: NO admin for any player. Bundled ValksGuard.exe and L2.exe are patched
    # to asInvoker, so CreateProcess starts them with normal user rights - no UAC,
    # no runas. Game must live in an ordinary writable folder (C:\VALKS, Desktop),
    # not Program Files / Windows.
    try {
        [void][System.Diagnostics.Process]::Start($psi)
    } catch {
        $code = 0
        try { $code = $_.Exception.NativeErrorCode } catch { }
        if ($code -eq 740 -or $_.Exception.Message -match 'elevation') {
            throw 'Star exe fail iska administrator. Razarhivirai V21 nanovo i natisni PLAY - patchat smenya exe failovete s asInvoker (bez admin).'
        } else { throw }
    }
}
# ---------- PLAY logic ----------
$play.Add_Click({
    if ($script:PlayStarted) { return }
    $script:PlayStarted = $true
    try {
        $play.Enabled = $false
        # V19: launcher disappears in the same second PLAY is clicked.
        # Guard splash, then logo splash, then the game. On any error the
        # launcher is shown again so the message is visible.
        $form.Hide()
        # Loading logo ONLY while patching. Guard shows its own splash once and
        # the game shows its logo once - launcher must not duplicate either.
        Show-LogoSplash
        Unblock-ValksFiles $script:Client

        if (-not $script:Client) { $script:Client = Find-Client }
        if (-not $script:Client) {
            Close-GuardSplash
            $form.Show(); $form.Activate()
            $script:Client = Download-Client
            Save-ClientPath $script:Client
            $form.Hide()
        }
        if (-not (Test-Path (Join-Path $script:Client 'system\L2.exe'))) {
            Set-Status 'GRESHKA: nyama system\L2.exe v client papkata.' $true
            Close-GuardSplash
            $form.Show(); $form.Activate()
            $play.Enabled = $true; $script:PlayStarted = $false; return
        }

        # V21: ordinary writable folder only - no admin. Program Files/Windows
        # would block patch + Option.ini writes for normal players.
        if ($script:Client -match '^(?i)[A-Z]:\\(Program Files( \(x86\))?|Windows)\\') {
            Set-Status 'GRESHKA: Igrata e v Program Files/Windows. Premesti papkata v obiknovena papka, naprimer C:\VALKS ili na Desktop, i opitai pak. Admin ne tryabva.' $true
            Close-GuardSplash
            $form.Show(); $form.Activate()
            $play.Enabled = $true; $script:PlayStarted = $false; return
        }

        # 1) Patch (includes asInvoker L2.exe + ValksGuard.exe, always copied)
        Set-Status 'Slagam VALKS patcha...'
        $sameFolder = ([System.IO.Path]::GetFullPath($script:Client).TrimEnd('\') -ieq
                       [System.IO.Path]::GetFullPath($script:Root).TrimEnd('\'))
        if (-not $sameFolder) {
            foreach ($sub2 in @('system', 'SysTextures')) {
                $src = Join-Path $script:Root $sub2
                $dst = Join-Path $script:Client $sub2
                if (Test-Path $src) {
                    if (-not (Test-Path $dst)) { New-Item -ItemType Directory -Path $dst | Out-Null }
                    # File by file: a locked file (splash/guard/game running) must NEVER stop PLAY.
                    foreach ($f in (Get-ChildItem $src -File -ErrorAction SilentlyContinue)) {
                        $target = Join-Path $dst $f.Name
                        try {
                            if ((Test-Path $target) -and ((Get-Item $target).Length -eq $f.Length) -and
                                ($f.Name -in 'valksguard_splash.jpg', 'guard.cfg')) { continue }
                            Copy-Item -LiteralPath $f.FullName -Destination $target -Force -ErrorAction Stop
                        } catch { }
                    }
                }
            }
        }

        Unblock-ValksFiles $script:Client
        $effectiveProfile = if ($script:Profile -eq 'Auto') { Get-AutoProfile } else { $script:Profile }
        Apply-Profile $script:Client $effectiveProfile
        Apply-FpsLimit $script:Client $script:FpsLimit
        $cache = Get-ChildItem (Join-Path $script:Client 'system') -Filter '*.dxvk-cache' -ErrorAction SilentlyContinue
        if (-not $cache) { Set-Status "Grafika: $effectiveProfile. Parvo puskane: shader cache se pravi - parviyat Valakas/Giran moje da zasekne malko, posle e mazno." }
        else { Set-Status "Grafika: $effectiveProfile, FPS limit: $(if ($script:FpsLimit -gt 0) { $script:FpsLimit } else { 'bez limit' })" }

        # 2) Proxy / tunnel connection - NEVER on the host PC: proxy would steal ports 2106/7777 from login/game server (spinning balls bug 2026-12-26).
        $isHostPc = (Test-Path 'C:\L2Valks\Classic\server\login') -or ($script:Client -like 'C:\L2Valks*')
        if ($isHostPc) {
            if (-not (Test-Listening 2106)) {
                Set-Status 'GRESHKA: Login serverat ne raboti! Startirai C:\L2Valks\Classic\server\login\LoginServer.vbs, izchakaj 10 sekundi i natisni PLAY pak.' $true
                Close-GuardSplash
                $form.Show(); $form.Activate()
                $play.Enabled = $true; $script:PlayStarted = $false; return
            }
            Set-Status 'Lokalna vrazka direktno kam servera (bez proxy).'
        } elseif ((Test-Listening 2106) -and (Test-Listening 7777)) {
            Set-Status 'Vrazkata veche raboti.'
        } else {
            Set-Status 'Startiram vrazkata kam VALKS servera...'
            $proxy = Join-Path $script:Root 'VALKS-PROXY.ps1'
            $script:ProxyProcess = Start-Process powershell -PassThru -WindowStyle Minimized -ArgumentList @(
                '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$proxy`"")
            $ok = $false
            for ($i = 0; $i -lt 20; $i++) {
                Start-Sleep -Milliseconds 500
                [System.Windows.Forms.Application]::DoEvents()
                if ((Test-Listening 2106) -and (Test-Listening 7777)) { $ok = $true; break }
            }
            if (-not $ok) {
                Set-Status 'Vrazkata ne tragna - zatvori drug server/launcher i opitai pak.' $true
                Close-GuardSplash
                $form.Show(); $form.Activate()
                $play.Enabled = $true; $script:PlayStarted = $false; return
            }
        }

        # Already running? Never start a second Guard/game.
        $already = $false
        foreach ($pn in @('ValksGuard','L2')) {
            foreach ($proc in @(Get-Process -Name $pn -ErrorAction SilentlyContinue)) {
                try { if ($proc.MainModule.FileName -ieq (Join-Path $script:Client "system\$pn.exe")) { $already = $true } } catch { }
            }
        }
        if ($already) {
            Close-GuardSplash
            $form.Close()
            return
        }
        # 3) VALKS GUARD + game: Guard checks PC/files, shows splash, starts L2.exe itself and guards it while playing.
        $guardExe = Join-Path $script:Client 'system\ValksGuard.exe'
        $guardStarted = $false
        if (Test-Path $guardExe) {
            try {
                Set-Status 'Startiram VALKS GUARD + igrata... Priyatna igra v VALKS FOREVER!'
                Start-Sleep -Milliseconds 800
                Close-GuardSplash; Start-ValksProcess $guardExe (Join-Path $script:Client 'system')
                $guardStarted = $true
            } catch {
                # User cancelled the UAC prompt: do not pop a second one for L2.exe.
                if ($_.Exception.Message -match 'cancel') { throw }
                $guardStarted = $false
            }
        }
        if (-not $guardStarted) {
            Set-Status 'VALKS GUARD lipsva - startiram igrata direktno. Priyatna igra v VALKS FOREVER!' $true
            Start-Sleep -Milliseconds 800
            Close-GuardSplash; Start-ValksProcess (Join-Path $script:Client 'system\L2.exe') (Join-Path $script:Client 'system')
        }
        if ($script:Profile -eq 'Auto') {
            $watch = Join-Path $script:Root 'VALKS-AUTO-WATCH.ps1'
            if (Test-Path $watch) {
                Start-Process powershell -WindowStyle Hidden -ArgumentList @(
                    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$watch`"",
                    '-Root', "`"$($script:Root)`"", '-ProfileName', $effectiveProfile)
            }
        }
        Start-Sleep -Milliseconds 1500
        Close-GuardSplash
        # V19: game is starting - launcher closes itself, nothing hangs around.
        $form.Close()
    } catch {
        Close-GuardSplash
        $form.Show(); $form.Activate()
        Set-Status "GRESHKA: $($_.Exception.Message)" $true
        $play.Enabled = $true; $script:PlayStarted = $false
    }
})

[void]$form.ShowDialog()
