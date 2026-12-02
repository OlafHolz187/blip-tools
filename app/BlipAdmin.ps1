# Blip Admin - Installationspakete für Freunde bauen
# Start: über BlipAdmin.exe
param([string]$BlipMode, [string]$BlipArg)

# Mit Adminrechten nur zum Ersetzen der Update-Dateien gestartet:
if ($BlipMode -eq 'applyupdate' -and $BlipArg -and (Test-Path -LiteralPath $BlipArg)) {
    try { Get-ChildItem -LiteralPath $BlipArg -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $PSScriptRoot $_.Name) -Force } } catch {}
    exit
}

Add-Type -AssemblyName System.Windows.Forms, System.Drawing, System.IO.Compression, System.IO.Compression.FileSystem
[System.Windows.Forms.Application]::EnableVisualStyles()

# ================================================================ Design (dunkles Theme)
$T = @{
    Bg          = [System.Drawing.Color]::FromArgb(16, 17, 21)
    Surface     = [System.Drawing.Color]::FromArgb(27, 29, 36)
    Raised      = [System.Drawing.Color]::FromArgb(42, 45, 55)
    Hover       = [System.Drawing.Color]::FromArgb(56, 60, 73)
    Input       = [System.Drawing.Color]::FromArgb(20, 21, 27)
    Border      = [System.Drawing.Color]::FromArgb(48, 51, 62)
    Text        = [System.Drawing.Color]::FromArgb(240, 242, 246)
    Muted       = [System.Drawing.Color]::FromArgb(138, 145, 160)
    Accent      = [System.Drawing.Color]::FromArgb(92, 124, 250)
    Accent2     = [System.Drawing.Color]::FromArgb(168, 85, 247)
    AccentHover = [System.Drawing.Color]::FromArgb(122, 148, 252)
    AccentDown  = [System.Drawing.Color]::FromArgb(76, 106, 230)
    Select      = [System.Drawing.Color]::FromArgb(40, 48, 92)
    Good        = [System.Drawing.Color]::FromArgb(52, 211, 153)
    Warn        = [System.Drawing.Color]::FromArgb(251, 191, 36)
    Bad         = [System.Drawing.Color]::FromArgb(248, 90, 90)
}
$B = @{}; foreach ($k in @($T.Keys)) { $B[$k] = New-Object System.Drawing.SolidBrush $T[$k] }
$fontUI    = New-Object System.Drawing.Font('Segoe UI', 10)
$fontSemi  = New-Object System.Drawing.Font('Segoe UI Semibold', 10)
$fontSmall = New-Object System.Drawing.Font('Segoe UI', 8.5)
$fontCap   = New-Object System.Drawing.Font('Segoe UI Semibold', 8.5)
$fontTitle = New-Object System.Drawing.Font('Segoe UI Semibold', 17)
$fontLogo  = New-Object System.Drawing.Font('Segoe UI Black', 17)
$iconFamily = 'Segoe MDL2 Assets'
foreach ($fam in (New-Object System.Drawing.Text.InstalledFontCollection).Families) { if ($fam.Name -eq 'Segoe Fluent Icons') { $iconFamily = $fam.Name } }
$fontIcon  = New-Object System.Drawing.Font($iconFamily, 11)
# Symbole (Segoe Fluent Icons / MDL2)
$Ico = @{ Add = [char]0xE710; Delete = [char]0xE74D; Save = [char]0xE74E; Folder = [char]0xE8B7; Refresh = [char]0xE72C
        Install = [char]0xE896; Settings = [char]0xE713; Upload = [char]0xE898; Package = [char]0xE7B8; New = [char]0xE8A5
        Build = [char]0xE90F; Copy = [char]0xE8C8; Reset = [char]0xE7A7; Users = [char]0xE716; Browse = [char]0xEC50 }

if (-not ('Blip.Native' -as [type])) {
    Add-Type -Namespace Blip -Name Native -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);
[DllImport("uxtheme.dll", CharSet = CharSet.Unicode)] public static extern int SetWindowTheme(IntPtr hwnd, string app, string id);
[DllImport("uxtheme.dll", EntryPoint = "#135")] public static extern int SetPreferredAppMode(int mode);
[DllImport("uxtheme.dll", EntryPoint = "#104")] public static extern void RefreshImmersiveColorPolicyState();
[DllImport("uxtheme.dll", EntryPoint = "#133")] public static extern bool AllowDarkModeForWindow(IntPtr hwnd, bool allow);
'@
}
try { [void][Blip.Native]::SetPreferredAppMode(1); [Blip.Native]::RefreshImmersiveColorPolicyState() } catch { }

function New-RoundPath([System.Drawing.Rectangle]$r, [int]$rad) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $d = [math]::Max(2, $rad * 2)
    $p.AddArc($r.X, $r.Y, $d, $d, 180, 90); $p.AddArc($r.Right - $d, $r.Y, $d, $d, 270, 90)
    $p.AddArc($r.Right - $d, $r.Bottom - $d, $d, $d, 0, 90); $p.AddArc($r.X, $r.Bottom - $d, $d, $d, 90, 90)
    $p.CloseFigure(); $p
}

# Weicher Lichtfleck (für Kopfzeile)
function Draw-Glow($g, [int]$x, [int]$y, [int]$w, [int]$h, [System.Drawing.Color]$c, [int]$alpha) {
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath; $p.AddEllipse($x, $y, $w, $h)
    $pb = New-Object System.Drawing.Drawing2D.PathGradientBrush($p)
    $pb.CenterColor = [System.Drawing.Color]::FromArgb($alpha, $c); $pb.SurroundColors = @([System.Drawing.Color]::FromArgb(0, $c))
    $g.FillPath($pb, $p); $pb.Dispose(); $p.Dispose()
}

function Set-DarkWindow($form) {
    $form.BackColor = $T.Bg; $form.ForeColor = $T.Text; $form.Font = $fontUI
    $form.Add_HandleCreated({
        param($s, $e)
        $v = 1; [void][Blip.Native]::DwmSetWindowAttribute($s.Handle, 20, [ref]$v, 4)
        $c = $T.Surface.R -bor ($T.Surface.G -shl 8) -bor ($T.Surface.B -shl 16); [void][Blip.Native]::DwmSetWindowAttribute($s.Handle, 35, [ref]$c, 4)
    })
    # Sanftes Einblenden beim Start
    $form.Opacity = 0
    $form.Add_Shown({
        param($s, $e)
        $ft = New-Object System.Windows.Forms.Timer
        $ft.Interval = 10; $ft.Tag = $s
        $ft.Add_Tick({ param($tm, $ea) $f = $tm.Tag; if ($f.Opacity -lt 1) { $f.Opacity = [math]::Min(1.0, $f.Opacity + 0.065) } else { $tm.Stop(); $tm.Dispose() } })
        $ft.Start()
    })
}

function Set-DarkScroll($c, [string]$theme = 'DarkMode_Explorer') {
    $c | Add-Member -NotePropertyName BlipTheme -NotePropertyValue $theme -Force
    $c.Add_HandleCreated({ param($s, $e) try { [void][Blip.Native]::AllowDarkModeForWindow($s.Handle, $true) } catch { }; [void][Blip.Native]::SetWindowTheme($s.Handle, $s.BlipTheme, $null) })
    if ($c.IsHandleCreated) { try { [void][Blip.Native]::AllowDarkModeForWindow($c.Handle, $true) } catch { }; [void][Blip.Native]::SetWindowTheme($c.Handle, $theme, $null) }
}

# ---------------------------------------------------------------- Buttons: rund, mit Symbol, Verlauf und Hover
function Format-Button($b, [string]$kind = 'normal', [string]$icon = '') {
    $b.FlatStyle = 'Flat'; $b.FlatAppearance.BorderSize = 0; $b.Cursor = 'Hand'; $b.Font = $fontSemi
    $b.Tag = "btn:$kind"
    $b | Add-Member -NotePropertyName BlipIcon -NotePropertyValue $icon -Force
    $b | Add-Member -NotePropertyName BlipHover -NotePropertyValue $false -Force
    $b | Add-Member -NotePropertyName BlipDown -NotePropertyValue $false -Force
    $b.Add_MouseEnter({ param($s, $e) $s.BlipHover = $true; $s.Invalidate() })
    $b.Add_MouseLeave({ param($s, $e) $s.BlipHover = $false; $s.BlipDown = $false; $s.Invalidate() })
    $b.Add_MouseDown({ param($s, $e) $s.BlipDown = $true; $s.Invalidate() })
    $b.Add_MouseUp({ param($s, $e) $s.BlipDown = $false; $s.Invalidate() })
    $b.Add_EnabledChanged({ param($s, $e) $s.Invalidate() })
    $b.Add_Paint({ param($s, $e) Draw-Button $s $e.Graphics })
}

function Draw-Button($s, $g) {
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'ClearTypeGridFit'
    $bg = $T.Bg; if ($s.Parent) { $bg = $s.Parent.BackColor }
    $g.Clear($bg)
    $r = New-Object System.Drawing.Rectangle(0, 0, ($s.Width - 1), ($s.Height - 1))
    $path = New-RoundPath $r 9
    $kind = ([string]$s.Tag).Substring(4)
    $fg = $T.Text
    if ($kind -eq 'primary') {
        if (-not $s.Enabled) { $g.FillPath((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(46, 52, 84))), $path); $fg = $T.Muted }
        else {
            $c1 = $T.Accent; $c2 = $T.Accent2
            if ($s.BlipHover) { $c1 = $T.AccentHover; $c2 = [System.Drawing.Color]::FromArgb(186, 120, 250) }
            if ($s.BlipDown) { $c1 = $T.AccentDown; $c2 = [System.Drawing.Color]::FromArgb(140, 70, 220) }
            $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($r, $c1, $c2, 0.0)
            $g.FillPath($lg, $path); $lg.Dispose(); $fg = [System.Drawing.Color]::White
        }
    } else {
        $fill = $T.Raised
        if (-not $s.Enabled) { $fill = $T.Surface; $fg = $T.Muted }
        elseif ($s.BlipDown) { $fill = $T.Input }
        elseif ($s.BlipHover) { if ($kind -eq 'danger') { $fill = [System.Drawing.Color]::FromArgb(74, 38, 46) } else { $fill = $T.Hover } }
        if ($kind -eq 'danger' -and $s.Enabled) { $fg = $T.Bad }
        $br = New-Object System.Drawing.SolidBrush $fill; $g.FillPath($br, $path); $br.Dispose()
        $pa = 30; if (-not $s.Enabled) { $pa = 16 }; $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb($pa, 255, 255, 255)); $g.DrawPath($pen, $path); $pen.Dispose()
    }
    if ($s.Enabled) { $gs = $g.Save(); $g.SetClip($path); $hh = New-Object System.Drawing.Rectangle(0, 0, $s.Width, [int]($s.Height / 2)); $sh = New-Object System.Drawing.Drawing2D.LinearGradientBrush($hh, [System.Drawing.Color]::FromArgb(72, 255, 255, 255), [System.Drawing.Color]::FromArgb(0, 255, 255, 255), 90.0); $g.FillRectangle($sh, $hh); $sh.Dispose(); $g.Restore($gs) }
    $path.Dispose()
    $flags = [System.Windows.Forms.TextFormatFlags]'NoPadding, SingleLine'
    $tw = [System.Windows.Forms.TextRenderer]::MeasureText($g, $s.Text, $s.Font, (New-Object System.Drawing.Size(9999, 99)), $flags).Width
    $iw = 0; if ($s.BlipIcon) { $iw = 22 }
    $x = [int](($s.Width - $tw - $iw) / 2)
    if ($s.BlipIcon) {
        $ir = New-Object System.Drawing.Rectangle($x, 0, 18, $s.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $s.BlipIcon, $fontIcon, $ir, $fg, [System.Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter, NoPadding')
    }
    $tr = New-Object System.Drawing.Rectangle(($x + $iw), 0, ($tw + 4), $s.Height)
    [System.Windows.Forms.TextRenderer]::DrawText($g, $s.Text, $s.Font, $tr, $fg, [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, NoPadding, SingleLine')
}

# ---------------------------------------------------------------- Karten
function Format-Card($g) {
    $g.BackColor = $T.Surface; $g.ForeColor = $T.Text
    $g.Padding = New-Object System.Windows.Forms.Padding(16, 20, 16, 16)
    $g.Add_Paint({
        param($s, $e)
        $gr = $e.Graphics; $gr.SmoothingMode = 'AntiAlias'
        $gr.Clear($s.Parent.BackColor)
        $rect = New-Object System.Drawing.Rectangle(0, 0, ($s.Width - 1), ($s.Height - 1))
        $path = New-RoundPath $rect 12
        $gcol = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, [System.Drawing.Color]::FromArgb(41, 45, 56), $T.Surface, 90.0)
        $gr.FillPath($gcol, $path); $gcol.Dispose()
        $gs0 = $gr.Save(); $gr.SetClip($path)
        $sheen = New-Object System.Drawing.Rectangle(0, 0, $s.Width, 28)
        $shb = New-Object System.Drawing.Drawing2D.LinearGradientBrush($sheen, [System.Drawing.Color]::FromArgb(24, 255, 255, 255), [System.Drawing.Color]::FromArgb(0, 255, 255, 255), 90.0)
        $gr.FillRectangle($shb, $sheen); $shb.Dispose()
        $gr.FillRectangle((New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(48, 255, 255, 255))), 0, 0, $s.Width, 1)
        $gr.Restore($gs0)
        $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(64, 255, 255, 255)); $gr.DrawPath($pen, $path); $pen.Dispose(); $path.Dispose()
        # kleiner Akzent-Strich vor der Überschrift
        $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Rectangle(16, 12, 3, 16)), $T.Accent, $T.Accent2, 90.0)
        $gr.FillRectangle($lg, 16, 12, 3, 16); $lg.Dispose()
        $r = New-Object System.Drawing.Rectangle(25, 9, ($s.Width - 40), 22)
        [System.Windows.Forms.TextRenderer]::DrawText($gr, $s.Text.ToUpper(), $fontCap, $r, $T.Muted, [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, EndEllipsis')
    })
}

function Set-LastColumnFill($lv) {
    $n = $lv.Columns.Count; if ($n -eq 0) { return }
    $w = 0; for ($i = 0; $i -lt $n - 1; $i++) { $w += $lv.Columns[$i].Width }
    $lv.Columns[$n - 1].Width = [math]::Max(90, $lv.ClientSize.Width - $w)
}

function Format-ListView($lv) {
    $lv.BackColor = $T.Input; $lv.ForeColor = $T.Text; $lv.BorderStyle = 'None'; $lv.OwnerDraw = $true
    $il = New-Object System.Windows.Forms.ImageList; $il.ImageSize = New-Object System.Drawing.Size(1, 38); $lv.SmallImageList = $il
    $lv | Add-Member -NotePropertyName BlipHot -NotePropertyValue -1 -Force
    $lv.Add_MouseMove({ param($s, $e) $hit = $s.GetItemAt(5, $e.Y); $i = -1; if ($hit) { $i = $hit.Index }; if ($i -ne $s.BlipHot) { $s.BlipHot = $i; $s.Invalidate() } })
    $lv.Add_MouseLeave({ param($s, $e) $s.BlipHot = -1; $s.Invalidate() })
    $lv.Add_DrawColumnHeader({
        param($s, $e)
        $e.Graphics.FillRectangle($B.Surface, $e.Bounds)
        $e.Graphics.FillRectangle($B.Border, $e.Bounds.X, ($e.Bounds.Bottom - 1), $e.Bounds.Width, 1)
        $r = $e.Bounds; $r.X += 12; $r.Width -= 12
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $e.Header.Text.ToUpper(), $fontCap, $r, $T.Muted, [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, EndEllipsis')
    })
    $lv.Add_DrawItem({ param($s, $e) })
    $lv.Add_DrawSubItem({
        param($s, $e)
        $bg = $B.Input
        if ($e.Item.Selected) { $bg = $B.Select } elseif ($e.ItemIndex -eq $s.BlipHot) { $bg = $B.Surface }
        $e.Graphics.FillRectangle($bg, $e.Bounds)
        if ($e.ColumnIndex -eq 0 -and $e.Item.Selected) {
            $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush((New-Object System.Drawing.Rectangle($e.Bounds.X, $e.Bounds.Y, 3, [math]::Max(1, $e.Bounds.Height))), $T.Accent, $T.Accent2, 90.0)
            $e.Graphics.FillRectangle($lg, $e.Bounds.X, $e.Bounds.Y, 3, $e.Bounds.Height); $lg.Dispose()
        }
        $e.Graphics.FillRectangle($B.Surface, $e.Bounds.X, ($e.Bounds.Bottom - 1), $e.Bounds.Width, 1)
        if ($e.Item.UseItemStyleForSubItems) { $col = $e.Item.ForeColor; $f = $e.Item.Font } else { $col = $e.SubItem.ForeColor; $f = $e.SubItem.Font }
        $r = $e.Bounds; $r.X += 12; $r.Width -= 14
        [System.Windows.Forms.TextRenderer]::DrawText($e.Graphics, $e.SubItem.Text, $f, $r, $col, [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, EndEllipsis')
    })
    $lv.Add_Resize({ param($s, $e) Set-LastColumnFill $s })
    Set-DarkScroll $lv
}

# ListBox mit eigenen Zeilen. Tag 'avatar' = Freundesliste mit Avatar, Online-Punkt und Untertitel
# ($script:GetFriendInfo liefert @{ Dot = Farbe; Sub = Text } für einen Namen)
function Format-ListBox($lb) {
    $lb.BackColor = $T.Input; $lb.ForeColor = $T.Text; $lb.BorderStyle = 'None'
    $lb.DrawMode = 'OwnerDrawFixed'
    if ($lb.Tag -eq 'avatar') { $lb.ItemHeight = 54 } else { $lb.ItemHeight = 26 }
    $lb.Add_DrawItem({
        param($s, $e)
        if ($e.Index -lt 0) { return }
        $g = $e.Graphics; $g.SmoothingMode = 'AntiAlias'
        $sel = ($e.State -band [System.Windows.Forms.DrawItemState]::Selected) -ne 0
        $bnd = $e.Bounds
        $g.FillRectangle($B.Input, $bnd)
        if ($sel) {
            $rr = New-Object System.Drawing.Rectangle(($bnd.X + 4), ($bnd.Y + 2), ($bnd.Width - 9), ($bnd.Height - 5))
            $p = New-RoundPath $rr 8; $g.FillPath($B.Select, $p); $p.Dispose()
        }
        $txt = [string]$s.Items[$e.Index]; $x = $bnd.X + 12
        if ($s.Tag -eq 'avatar' -and $txt) {
            $c = New-Object System.Drawing.Rectangle(($bnd.X + 12), ($bnd.Y + 9), 36, 36)
            $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($c, $T.Accent, $T.Accent2, 45.0)
            $g.FillEllipse($lg, $c); $lg.Dispose()
            [System.Windows.Forms.TextRenderer]::DrawText($g, $txt.Substring(0, 1).ToUpper(), $fontSemi, $c, [System.Drawing.Color]::White, [System.Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter')
            $info = @{ Dot = $T.Muted; Sub = '' }
            if ($script:GetFriendInfo) { $info = & $script:GetFriendInfo $txt }
            $ringBg = $T.Input; if ($sel) { $ringBg = $T.Select }
            $g.FillEllipse((New-Object System.Drawing.SolidBrush $ringBg), ($c.Right - 12), ($c.Bottom - 12), 14, 14)
            $g.FillEllipse((New-Object System.Drawing.SolidBrush $info.Dot), ($c.Right - 9), ($c.Bottom - 9), 8, 8)
            $x += 48
            $r1 = New-Object System.Drawing.Rectangle($x, ($bnd.Y + 8), [math]::Max(10, $bnd.Right - $x - 8), 22)
            $r2 = New-Object System.Drawing.Rectangle($x, ($bnd.Y + 28), [math]::Max(10, $bnd.Right - $x - 8), 18)
            [System.Windows.Forms.TextRenderer]::DrawText($g, $txt, $fontSemi, $r1, $T.Text, [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, EndEllipsis')
            [System.Windows.Forms.TextRenderer]::DrawText($g, $info.Sub, $fontSmall, $r2, $T.Muted, [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, EndEllipsis')
            return
        }
        $col = $T.Text; if ($txt.EndsWith('/') -or $txt.StartsWith('(')) { $col = $T.Muted }
        $r = New-Object System.Drawing.Rectangle($x, $bnd.Y, [math]::Max(10, $bnd.Right - $x - 6), $bnd.Height)
        [System.Windows.Forms.TextRenderer]::DrawText($g, $txt, $s.Font, $r, $col, [System.Windows.Forms.TextFormatFlags]'Left, VerticalCenter, PathEllipsis')
    })
    Set-DarkScroll $lb
}

function Format-Grid($g) {
    $g.BorderStyle = 'None'; $g.BackgroundColor = $T.Input; $g.GridColor = $T.Surface
    $g.EnableHeadersVisualStyles = $false; $g.CellBorderStyle = 'SingleHorizontal'
    $g.ColumnHeadersBorderStyle = 'None'; $g.ColumnHeadersHeightSizeMode = 'DisableResizing'; $g.ColumnHeadersHeight = 36
    $g.RowTemplate.Height = 34
    $pad = New-Object System.Windows.Forms.Padding(10, 0, 0, 0)
    $h = $g.ColumnHeadersDefaultCellStyle
    $h.BackColor = $T.Surface; $h.ForeColor = $T.Muted; $h.Font = $fontCap; $h.SelectionBackColor = $T.Surface; $h.Padding = $pad
    $c = $g.DefaultCellStyle
    $c.BackColor = $T.Input; $c.ForeColor = $T.Text; $c.SelectionBackColor = $T.Select; $c.SelectionForeColor = $T.Text; $c.Padding = $pad
    Set-DarkScroll $g
}

function Set-Theme($c) {
    switch ($c.GetType().Name) {
        'Button'       { if (-not ([string]$c.Tag).StartsWith('btn:')) { Format-Button $c } }
        'TextBox'      { $c.BackColor = $T.Input; $c.ForeColor = $T.Text; $c.BorderStyle = 'FixedSingle'; if ($c.Multiline) { Set-DarkScroll $c } }
        'ComboBox'     { $c.FlatStyle = 'Flat'; $c.BackColor = $T.Input; $c.ForeColor = $T.Text; Set-DarkScroll $c 'DarkMode_CFD' }
        'CheckBox'     { $c.FlatStyle = 'Flat'; $c.ForeColor = $T.Text; $c.Cursor = 'Hand' }
        'ListBox'      { Format-ListBox $c }
        'ListView'     { Format-ListView $c }
        'DataGridView' { Format-Grid $c }
        'GroupBox'     { Format-Card $c }
    }
    foreach ($ch in $c.Controls) { Set-Theme $ch }
}

# Kleines farbiges Etikett (z.B. "● Online")
function New-Pill([string]$text, [System.Drawing.Color]$color) {
    $l = New-Object System.Windows.Forms.Label
    $l.AutoSize = $true; $l.Text = $text; $l.ForeColor = $color; $l.BackColor = $T.Raised; $l.Font = $fontSemi
    $l.Padding = New-Object System.Windows.Forms.Padding(10, 6, 10, 6)
    $l
}

# Kopfzeile mit leuchtendem Hintergrund, Logo, Titel und Untertitel
function New-Header([string]$title, [string]$subtitle) {
    $h = New-Object System.Windows.Forms.Panel
    $h.Dock = 'Top'; $h.Height = 86; $h.BackColor = $T.Surface
    $dbp = [System.Windows.Forms.Control].GetProperty('DoubleBuffered', [System.Reflection.BindingFlags]'NonPublic, Instance'); $dbp.SetValue($h, $true, $null)
    $h | Add-Member -NotePropertyName BlipPhase -NotePropertyValue 0.0 -Force
    $h | Add-Member -NotePropertyName BlipCache -NotePropertyValue $null -Force
    if ($null -eq $script:BlipLogo) {
        $script:BlipLogo = $false
        try { $__lp = Join-Path $AppDir 'logo.png'; if (Test-Path $__lp) { $__b = [IO.File]::ReadAllBytes($__lp); $script:BlipLogoMs = New-Object IO.MemoryStream (, $__b); $script:BlipLogo = [System.Drawing.Image]::FromStream($script:BlipLogoMs) } } catch {}
    }
    $h.Add_Paint({
        param($s, $e)
        $g = $e.Graphics
        if ((-not $s.BlipCache) -or ($s.BlipCache.Width -ne $s.Width) -or ($s.BlipCache.Height -ne $s.Height)) {
            if ($s.BlipCache) { $s.BlipCache.Dispose() }
            $bmp = New-Object System.Drawing.Bitmap ([math]::Max(1, $s.Width)), ([math]::Max(1, $s.Height))
            $cg = [System.Drawing.Graphics]::FromImage($bmp); $cg.SmoothingMode = 'AntiAlias'
            $cg.Clear($T.Surface)
            Draw-Glow $cg -150 -150 520 300 $T.Accent2 50
            Draw-Glow $cg ($s.Width - 420) -180 560 320 $T.Accent 42
            Draw-Glow $cg 0 -6 100 100 $T.Accent2 72
            $r = New-Object System.Drawing.Rectangle(22, 17, 52, 52)
            $path = New-RoundPath $r 14
            if ($script:BlipLogo -is [System.Drawing.Image]) {
                $gs = $cg.Save(); $cg.SetClip($path); $cg.DrawImage($script:BlipLogo, $r); $cg.Restore($gs)
                $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(140, 255, 255, 255), 1.5); $cg.DrawPath($pen, $path); $pen.Dispose()
            } else {
                $lg = New-Object System.Drawing.Drawing2D.LinearGradientBrush($r, $T.Accent, $T.Accent2, 45.0)
                $cg.FillPath($lg, $path); $lg.Dispose()
                [System.Windows.Forms.TextRenderer]::DrawText($cg, 'B', $fontLogo, $r, [System.Drawing.Color]::White, [System.Windows.Forms.TextFormatFlags]'HorizontalCenter, VerticalCenter')
            }
            $path.Dispose()
            $line = New-Object System.Drawing.Rectangle(0, ($s.Height - 2), [math]::Max(1, $s.Width), 2)
            $lb = New-Object System.Drawing.Drawing2D.LinearGradientBrush($line, $T.Accent, $T.Accent2, 0.0)
            $cg.FillRectangle($lb, $line); $lb.Dispose()
            $cg.Dispose()
            $s.BlipCache = $bmp
        }
        $g.DrawImageUnscaled($s.BlipCache, 0, 0)
        $sw = [math]::Max(1, $s.Width); $shim = [int](((([double]$s.BlipPhase * 7) % ($sw + 360)) - 180))
        $hr = New-Object System.Drawing.Rectangle($shim, ($s.Height - 3), 200, 3)
        $hb = New-Object System.Drawing.Drawing2D.LinearGradientBrush($hr, [System.Drawing.Color]::White, [System.Drawing.Color]::White, 0.0)
        $cb = New-Object System.Drawing.Drawing2D.ColorBlend 3
        $cb.Colors = @([System.Drawing.Color]::FromArgb(0, 255, 255, 255), [System.Drawing.Color]::FromArgb(210, 255, 255, 255), [System.Drawing.Color]::FromArgb(0, 255, 255, 255))
        $cb.Positions = @(0.0, 0.5, 1.0); $hb.InterpolationColors = $cb
        $g.FillRectangle($hb, $hr); $hb.Dispose()
    })
    $h.Add_Resize({ param($s, $e) if ($s.BlipCache) { $s.BlipCache.Dispose(); $s.BlipCache = $null }; $s.Invalidate() })
    $h.Add_HandleCreated({
        param($s, $e)
        $at = New-Object System.Windows.Forms.Timer
        $at.Interval = 40; $at.Tag = $s
        $at.Add_Tick({ param($tm, $ea) $hp = $tm.Tag; $hp.BlipPhase = [double]$hp.BlipPhase + 1; $hp.Invalidate((New-Object System.Drawing.Rectangle(0, ($hp.Height - 4), $hp.Width, 4))) })
        $at.Start()
        $s | Add-Member -NotePropertyName BlipTimer -NotePropertyValue $at -Force
        $s.Add_Disposed({ param($d, $e2) if ($d.BlipTimer) { $d.BlipTimer.Stop(); $d.BlipTimer.Dispose() }; if ($d.BlipCache) { $d.BlipCache.Dispose() } })
        $frm = $s.FindForm()
        if ($frm) {
            $frm.Add_ResizeBegin({ $at.Stop() }.GetNewClosure())
            $frm.Add_ResizeEnd({ $at.Start() }.GetNewClosure())
            $frm.Add_Deactivate({ $at.Stop() }.GetNewClosure())
            $frm.Add_Activated({ $at.Start() }.GetNewClosure())
        }
    })
    $tv = New-Object System.Windows.Forms.Label
    $tv.Text = $title; $tv.Font = $fontTitle; $tv.AutoSize = $true; $tv.Location = New-Object System.Drawing.Point(88, 14); $tv.ForeColor = $T.Text; $tv.BackColor = [System.Drawing.Color]::Transparent
    $st = New-Object System.Windows.Forms.Label
    $st.Text = $subtitle; $st.AutoSize = $true; $st.Location = New-Object System.Drawing.Point(90, 50); $st.ForeColor = $T.Muted; $st.BackColor = [System.Drawing.Color]::Transparent
    $h.Controls.AddRange(@($tv, $st))
    $h
}
# ================================================================ Ende Design

# ================================================================ Online: Updates
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$AppDir = $PSScriptRoot
$AppVersion = '0.0.0'
try { $AppVersion = (Get-Content (Join-Path $AppDir 'version.txt') -Raw -ErrorAction Stop).Trim() } catch { }
$UpdateUrl = ''
try { $UpdateUrl = [string](Get-Content (Join-Path $AppDir 'config.json') -Raw -ErrorAction Stop | ConvertFrom-Json).updateUrl } catch { }

function Test-NewerVersion([string]$a, [string]$b) { try { return ([version]$a) -gt ([version]$b) } catch { return $false } }

# Liefert die Update-Info (version.json), wenn online eine neuere Version liegt
function Get-UpdateInfo {
    if (-not $UpdateUrl) { return $null }
    try {
        $v = Invoke-RestMethod -Uri ($UpdateUrl + 'version.json?t=' + [DateTime]::UtcNow.Ticks) -TimeoutSec 8 -UseBasicParsing
        if ($v.version -and (Test-NewerVersion ([string]$v.version) $AppVersion)) { return $v }
    } catch { }
    $null
}

# Lädt die Programmdateien, prüft die Prüfsummen und ersetzt die alten Dateien
function Install-AppUpdate($info, [string[]]$files) {
    $tmp = Join-Path $env:TEMP ('BlipUpdate_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        foreach ($f in $files) {
            $want = [string]$info.files.$f
            if (-not $want) { throw "Update enthält $f nicht" }
            $dst = Join-Path $tmp $f
            Invoke-WebRequest -Uri ($UpdateUrl + 'app/' + $f + '?t=' + [DateTime]::UtcNow.Ticks) -OutFile $dst -UseBasicParsing -TimeoutSec 120
            if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -ne $want.ToUpper()) { throw "Prüfsumme von $f stimmt nicht" }
        }
        [IO.File]::WriteAllText((Join-Path $tmp 'version.txt'), [string]$info.version)
        $all = @($files) + 'version.txt'
        $direct = $true
        try { foreach ($f in $all) { Copy-Item -LiteralPath (Join-Path $tmp $f) -Destination (Join-Path $AppDir $f) -Force -ErrorAction Stop } }
        catch { $direct = $false }
        if (-not $direct) {
            # Keine Schreibrechte (z.B. Program Files) -> einmal mit Adminrechten über die eigene EXE ersetzen
            $exe = Get-ChildItem -LiteralPath (Split-Path $AppDir) -Filter 'Blip*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*Setup*' -and $_.Name -notlike '*uninstall*' } | Select-Object -First 1
            if (-not $exe) { throw 'Keine Schreibrechte zum Aktualisieren.' }
            Start-Process -FilePath $exe.FullName -ArgumentList 'applyupdate', $tmp -Verb RunAs -Wait | Out-Null
            $now = ''; for ($i = 0; $i -lt 20; $i++) { try { $now = (Get-Content (Join-Path $AppDir 'version.txt') -Raw).Trim() } catch {}; if ($now -eq [string]$info.version) { break }; Start-Sleep -Milliseconds 300 }
            if ($now -ne [string]$info.version) { throw 'Aktualisierung abgebrochen.' }
        }
    } finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
}

# Startet das Programm neu (über die EXE, falls installiert)
function Restart-App {
    $exe = Get-ChildItem -LiteralPath (Split-Path $AppDir) -Filter 'Blip*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*Setup*' } | Select-Object -First 1
    if ($exe) { Start-Process -FilePath $exe.FullName -WorkingDirectory $exe.DirectoryName }
    else { [void][System.Windows.Forms.MessageBox]::Show('Update installiert. Bitte das Programm neu starten.', 'Blip') }
    [Environment]::Exit(0)
}

# Firebase-Schlüssel dürfen kein . # $ [ ] / enthalten
function Get-SafeKey([string]$s) { ($s -replace '[.#$\[\]/]', '_').Trim() }
# ================================================================ Ende Online


$baseDir     = Join-Path $env:APPDATA 'BlipAdmin'
$projDir     = Join-Path $baseDir 'Projekte'
$friendsFile = Join-Path $baseDir 'freunde.json'
$onlineFile  = Join-Path $baseDir 'online.json'

# Online-Einstellungen: Firebase (Status) und GitHub (Updates)
$script:online = [pscustomobject]@{ firebaseUrl = ''; firebaseKey = ''; repoUrl = ''; repoDir = '' }
if (Test-Path $onlineFile) {
    try { $j = Get-Content $onlineFile -Raw | ConvertFrom-Json; foreach ($k in 'firebaseUrl', 'firebaseKey', 'repoUrl', 'repoDir') { if ($j.$k) { $script:online.$k = [string]$j.$k } } } catch { }
}
function Save-Online { $script:online | ConvertTo-Json | Set-Content $onlineFile -Encoding UTF8 }
New-Item -ItemType Directory -Force -Path $projDir | Out-Null

# Installer-Typen: Code + Standard-Parameter für stille Installation
$types = [ordered]@{
    'Inno Setup'                    = @('inno', '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-')
    'NSIS (Nullsoft)'               = @('nsis', '/S')
    'MSI'                           = @('msi', '/qn /norestart')
    'InstallShield'                 = @('installshield', '/s /v"/qn"')
    'Eigene Parameter'              = @('custom', '')
    'Portable (nur entpacken, kein Installer)' = @('portable', '')
}
function Get-TypeName($code) {
    if ($code -eq 'none') { $code = 'portable' }
    foreach ($k in $types.Keys) { if ($types[$k][0] -eq $code) { return $k } }
    'Inno Setup'
}

function New-Project {
    @{ name = ''; archiv = ''; passwort = ''; installer = ''; typ = 'inno'; parameter = $types['Inno Setup'][1]
       installOrdner = ''; uebergeben = $true; vExe = ''; vName = ''; hashFuer = ''; hash = ''
       regeln = (New-Object System.Collections.ArrayList) }
}

# SHA256 in Blöcken, damit das Fenster bei 13-GB-Dateien nicht einfriert
function Get-HashWithProgress($path, [scriptblock]$onProgress) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($path)
    $buf = New-Object byte[] (8MB); $total = [math]::Max([long]1, [long]$fs.Length); $done = 0; $last = [DateTime]::Now
    try {
        while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
            [void]$sha.TransformBlock($buf, 0, $n, $null, 0); $done += $n
            if (([DateTime]::Now - $last).TotalMilliseconds -gt 250) {
                & $onProgress ([int](100 * $done / $total)); [System.Windows.Forms.Application]::DoEvents(); $last = [DateTime]::Now
            }
        }
        [void]$sha.TransformFinalBlock($buf, 0, 0)
        ([BitConverter]::ToString($sha.Hash) -replace '-', '')
    } finally { $fs.Dispose(); $sha.Dispose() }
}
$script:proj = New-Project
$script:currentFriend = $null
$script:loading = $false

# ---------------------------------------------------------------- Fenster
$form = New-Object System.Windows.Forms.Form
$form.Text = 'HMO Admin'
$form.Size = New-Object System.Drawing.Size(1160, 880)
$form.MinimumSize = New-Object System.Drawing.Size(1000, 760)
$form.StartPosition = 'CenterScreen'
Set-DarkWindow $form

function New-Button($text, $x, $y, $w) {
    $b = New-Object System.Windows.Forms.Button
    $b.Text = $text; $b.Location = New-Object System.Drawing.Point($x, $y)
    $b.Size = New-Object System.Drawing.Size($w, 34); $b
}

# --- Projektleiste oben
$top = New-Object System.Windows.Forms.Panel
$top.Dock = 'Top'; $top.Height = 54
$lblP = New-Object System.Windows.Forms.Label
$lblP.Text = 'Programm:'; $lblP.AutoSize = $true; $lblP.Location = New-Object System.Drawing.Point(2, 17)
$cmbProj = New-Object System.Windows.Forms.ComboBox
$cmbProj.Location = New-Object System.Drawing.Point(85, 13); $cmbProj.Width = 360
$btnNew  = New-Button 'Neu' 458 10 80
$btnSave = New-Button 'Speichern' 546 10 104
$btnDel  = New-Button 'Löschen' 658 10 92
$top.Controls.AddRange(@($lblP, $cmbProj, $btnNew, $btnSave, $btnDel))

# --- Freunde links
$grpF = New-Object System.Windows.Forms.GroupBox
$grpF.Text = 'Freunde'; $grpF.Dock = 'Left'; $grpF.Width = 250
$lstF = New-Object System.Windows.Forms.ListBox
$lstF.Dock = 'Fill'; $lstF.IntegralHeight = $false; $lstF.Tag = 'avatar'
$pF = New-Object System.Windows.Forms.Panel
$pF.Height = 92; $pF.Width = 216; $pF.Dock = 'Bottom'
$txtF = New-Object System.Windows.Forms.TextBox
$txtF.Location = New-Object System.Drawing.Point(0, 12); $txtF.Width = 216; $txtF.Anchor = 'Top, Left, Right'
$btnFAdd = New-Button 'Hinzufügen' 0 48 112
$btnFDel = New-Button 'Entfernen' 118 48 98
$pF.Controls.AddRange(@($txtF, $btnFAdd, $btnFDel))
$lblFInfo = New-Object System.Windows.Forms.Label
$lblFInfo.Dock = 'Bottom'; $lblFInfo.Height = 64; $lblFInfo.ForeColor = $T.Muted; $lblFInfo.Font = $fontSmall
$lblFInfo.Padding = New-Object System.Windows.Forms.Padding(4, 8, 4, 0)
$grpF.Controls.Add($lstF); $grpF.Controls.Add($lblFInfo); $grpF.Controls.Add($pF); $lstF.BringToFront()

# --- Bauen unten
$bottom = New-Object System.Windows.Forms.Panel
$bottom.Dock = 'Bottom'; $bottom.Height = 62
$btnBuild = New-Button 'Paket für ausgewählten Freund bauen' 0 16 300
$btnBuildAll = New-Button 'Pakete für alle Freunde bauen' 310 16 260
$lblStatus = New-Object System.Windows.Forms.Label
$lblStatus.AutoSize = $true; $lblStatus.Location = New-Object System.Drawing.Point(588, 24); $lblStatus.ForeColor = $T.Muted
$bottom.Controls.AddRange(@($btnBuild, $btnBuildAll, $lblStatus))
function Set-Status($tv) { $lblStatus.Text = $tv; [System.Windows.Forms.Application]::DoEvents() }

# --- Mitte
$center = New-Object System.Windows.Forms.Panel
$center.Dock = 'Fill'; $center.Padding = New-Object System.Windows.Forms.Padding(14, 0, 0, 0)

$grpP = New-Object System.Windows.Forms.GroupBox
$grpP.Text = 'Programm (gilt für alle Freunde gleich)'; $grpP.Dock = 'Top'; $grpP.Height = 396
$tbl = New-Object System.Windows.Forms.TableLayoutPanel
$tbl.Dock = 'Fill'; $tbl.ColumnCount = 3
[void]$tbl.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute', 170)))
[void]$tbl.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Percent', 100)))
[void]$tbl.ColumnStyles.Add((New-Object System.Windows.Forms.ColumnStyle('Absolute', 190)))
$grpP.Controls.Add($tbl)

function Add-Row($label, $ctrl, $extra) {
    $r = $tbl.RowCount; $tbl.RowCount++
    [void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 35)))
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $label; $l.AutoSize = $true; $l.Anchor = 'Left'
    $tbl.Controls.Add($l, 0, $r)
    if ($ctrl) { $ctrl.Dock = 'Fill'; $tbl.Controls.Add($ctrl, 1, $r) }
    if ($extra) { $extra.Dock = 'Fill'; $tbl.Controls.Add($extra, 2, $r) }
}
$txtArch = New-Object System.Windows.Forms.TextBox
$btnArch = New-Object System.Windows.Forms.Button; $btnArch.Text = 'Durchsuchen...'
Add-Row 'Archiv (.rar / .zip / .7z):' $txtArch $btnArch

$txtPw = New-Object System.Windows.Forms.TextBox; $txtPw.UseSystemPasswordChar = $true
$chkPw = New-Object System.Windows.Forms.CheckBox; $chkPw.Text = 'Passwort anzeigen'
Add-Row 'Archiv-Passwort:' $txtPw $chkPw

$cmbInst = New-Object System.Windows.Forms.ComboBox
Add-Row 'Installer im Archiv:' $cmbInst $null

$cmbType = New-Object System.Windows.Forms.ComboBox
$cmbType.DropDownStyle = 'DropDownList'
foreach ($k in $types.Keys) { [void]$cmbType.Items.Add($k) }
Add-Row 'Installer-Typ:' $cmbType $null

$txtParam = New-Object System.Windows.Forms.TextBox
Add-Row 'Parameter (still):' $txtParam $null

$txtDir = New-Object System.Windows.Forms.TextBox
$chkPass = New-Object System.Windows.Forms.CheckBox; $chkPass.Text = 'an Installer übergeben'
Add-Row 'Installationsordner:' $txtDir $chkPass

$txtVExe = New-Object System.Windows.Forms.ComboBox
Add-Row 'Verknüpfung auf (Exe):' $txtVExe $null

$txtVName = New-Object System.Windows.Forms.TextBox
Add-Row 'Name der Verknüpfung:' $txtVName $null

$hint = New-Object System.Windows.Forms.Label
$hint.AutoSize = $false; $hint.Dock = 'Fill'; $hint.ForeColor = $T.Muted
$hint.Text = "Platzhalter: {Games} = Spiele-Ordner, den jeder Freund selbst einstellt.  {ProgramFiles} {ProgramFilesX86} {LocalAppData} {AppData} {Desktop} {Documents}`n" +
             "Installationsordner leer = nach der Installation automatisch erkennen.  Portable: z.B. {Games}\MeinSpiel.  Verknüpfung leer = keine."
$r = $tbl.RowCount; $tbl.RowCount++
[void]$tbl.RowStyles.Add((New-Object System.Windows.Forms.RowStyle('Absolute', 50)))
$tbl.Controls.Add($hint, 0, $r); $tbl.SetColumnSpan($hint, 3)

# --- Regeln pro Freund
$grpR = New-Object System.Windows.Forms.GroupBox
$grpR.Dock = 'Fill'; $grpR.Text = 'Dateien verschieben'
$split = New-Object System.Windows.Forms.SplitContainer
$split.Dock = 'Fill'; $split.SplitterWidth = 14
$grpR.Controls.Add($split)

$lblA = New-Object System.Windows.Forms.Label
$lblA.Dock = 'Top'; $lblA.Height = 26; $lblA.ForeColor = $T.Muted; $lblA.Text = 'Inhalt des Archivs (Doppelklick = Regel hinzufügen):'
$lstA = New-Object System.Windows.Forms.ListBox
$lstA.Dock = 'Fill'; $lstA.IntegralHeight = $false; $lstA.HorizontalScrollbar = $false
$split.Panel1.Controls.Add($lstA); $split.Panel1.Controls.Add($lblA); $lstA.BringToFront()

$grid = New-Object System.Windows.Forms.DataGridView
$grid.Dock = 'Fill'; $grid.RowHeadersVisible = $false; $grid.AutoSizeColumnsMode = 'Fill'
[void]$grid.Columns.Add('quelle', 'Quelle im Archiv')
[void]$grid.Columns.Add('ziel', 'Ziel (leer = Installationsordner)')
$pR = New-Object System.Windows.Forms.Panel
$pR.Dock = 'Bottom'; $pR.Height = 76
$btnRDel = New-Button 'Regel löschen' 0 10 120
$btnRAll = New-Button 'Diese Regeln für alle Freunde übernehmen' 128 10 320
$lblR = New-Object System.Windows.Forms.Label
$lblR.AutoSize = $true; $lblR.ForeColor = $T.Muted; $lblR.Location = New-Object System.Drawing.Point(0, 52)
$lblR.Text = 'Tipp: Ordner/* verschiebt nur den Inhalt.  Ziel "plugins" = Unterordner.'
$pR.Controls.AddRange(@($btnRDel, $btnRAll, $lblR))
$split.Panel2.Controls.Add($grid); $split.Panel2.Controls.Add($pR); $grid.BringToFront()

$gap = New-Object System.Windows.Forms.Panel; $gap.Dock = 'Top'; $gap.Height = 14
$center.Controls.Add($grpR); $center.Controls.Add($gap); $center.Controls.Add($grpP); $grpR.BringToFront()

$body = New-Object System.Windows.Forms.Panel
$body.Dock = 'Fill'; $body.Padding = New-Object System.Windows.Forms.Padding(18, 10, 18, 14)
$body.Controls.Add($center); $body.Controls.Add($grpF); $body.Controls.Add($top); $body.Controls.Add($bottom)
$center.BringToFront()
$header = New-Header 'HMO Admin' 'Pakete bauen und verschicken'
$form.Controls.Add($body); $form.Controls.Add($header); $body.BringToFront()

# ---------------------------------------------------------------- Logik
function Save-GridToProject {
    if (-not $script:currentFriend) { return }
    [void]$grid.EndEdit()
    $keep = @($script:proj.regeln | Where-Object { $_.freund -ne $script:currentFriend })
    $script:proj.regeln = New-Object System.Collections.ArrayList
    foreach ($k in $keep) { [void]$script:proj.regeln.Add($k) }
    foreach ($row in $grid.Rows) {
        if ($row.IsNewRow) { continue }
        $q = ([string]$row.Cells[0].Value).Trim()
        if (-not $q) { continue }
        [void]$script:proj.regeln.Add(@{ freund = $script:currentFriend; quelle = $q; ziel = ([string]$row.Cells[1].Value).Trim() })
    }
}

function Show-FriendRules {
    $grid.Rows.Clear()
    $f = $script:currentFriend
    if ($f) { $grpR.Text = "Dateien verschieben für: $f" } else { $grpR.Text = 'Dateien verschieben - erst links einen Freund auswählen' }
    $grid.Enabled = [bool]$f
    if ($f) { foreach ($r in $script:proj.regeln) { if ($r.freund -eq $f) { [void]$grid.Rows.Add($r.quelle, $r.ziel) } } }
}

function Get-UnrarPath {
    @("$env:ProgramFiles\WinRAR\UnRAR.exe", "${env:ProgramFiles(x86)}\WinRAR\UnRAR.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
}

function Update-ArchiveList {
    $lstA.Items.Clear(); $cmbInst.Items.Clear(); $txtVExe.Items.Clear()
    $p = $txtArch.Text.Trim()
    if (-not $p -or -not (Test-Path -LiteralPath $p)) { return }
    $pw = $txtPw.Text
    $lines = @()
    # Mit WinRAR/7-Zip lesen (können Passwörter), sonst Windows-tar
    $unrar = Get-UnrarPath
    $7z = @("$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    $pwArg = '-p-'; if ($pw) { $pwArg = "-p$pw" }
    if ($unrar -and $p -match '\.rar$') {
        foreach ($l in @(& $unrar vt $pwArg -c- $p 2>$null)) {
            if ($l -match '^\s*Name:\s*(.+)$') { $cur = $Matches[1].Trim() -replace '\\', '/' }
            elseif ($l -match '^\s*Type:\s*Directory') { $lines += "$cur/"; $cur = $null }
            elseif ($l -match '^\s*Type:\s*File' -and $cur) { $lines += $cur; $cur = $null }
        }
    }
    if ($lines.Count -eq 0 -and $7z) {
        $cur = $null
        foreach ($l in @(& $7z l -ba -slt $pwArg $p 2>$null)) {
            if ($l -match '^Path = (.+)$') { if ($cur) { $lines += $cur }; $cur = $Matches[1] -replace '\\', '/' }
            elseif ($l -match '^Folder = \+' -and $cur) { $cur = "$cur/" }
        }
        if ($cur) { $lines += $cur }
    }
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if ($lines.Count -eq 0 -and (Test-Path $tar)) { $lines = @(& $tar -tf $p 2>$null) }
    if ($lines.Count -eq 0) {
        if ($pw) { [void]$lstA.Items.Add('(Inhalt nicht lesbar - Passwort falsch? Pfade sonst von Hand eintragen)'); return }
        [void]$lstA.Items.Add('(Inhalt nicht lesbar - Pfade bitte von Hand eintragen)')
        return
    }
    $set = New-Object 'System.Collections.Generic.SortedSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
    foreach ($l in $lines) {
        $e = ($l -replace '\\', '/').Trim().TrimEnd('/')
        if (-not $e) { continue }
        $parts = $e -split '/'
        for ($i = 1; $i -lt $parts.Count; $i++) { [void]$set.Add((($parts[0..($i - 1)]) -join '/') + '/') }
        if ($l.TrimEnd().EndsWith('/')) { [void]$set.Add("$e/") }
        else {
            [void]$set.Add($e)
            if ($e -match '\.(exe|msi)$') { [void]$cmbInst.Items.Add($e) }
            if ($e -match '\.exe$') { [void]$txtVExe.Items.Add($e) }
        }
    }
    foreach ($s in $set) { [void]$lstA.Items.Add($s) }
}

function Read-UI {
    Save-GridToProject
    $p = $script:proj
    $p.name = $cmbProj.Text.Trim(); $p.archiv = $txtArch.Text.Trim(); $p.passwort = $txtPw.Text; $p.installer = $cmbInst.Text.Trim()
    $p.typ = $types[[string]$cmbType.SelectedItem][0]; $p.parameter = $txtParam.Text
    $p.installOrdner = $txtDir.Text.Trim(); $p.uebergeben = $chkPass.Checked
    $p.vExe = $txtVExe.Text.Trim(); $p.vName = $txtVName.Text.Trim()
}

function Write-UI {
    $script:loading = $true
    $p = $script:proj
    $cmbProj.Text = $p.name; $txtArch.Text = $p.archiv; $txtPw.Text = $p.passwort
    Update-ArchiveList
    $cmbInst.Text = $p.installer
    $cmbType.SelectedItem = Get-TypeName $p.typ
    $txtParam.Text = $p.parameter; $txtDir.Text = $p.installOrdner; $chkPass.Checked = [bool]$p.uebergeben
    $txtVExe.Text = $p.vExe; $txtVName.Text = $p.vName
    $cmbInst.Enabled = -not (Test-Portable $p.typ)
    $chkPass.Enabled = @('inno', 'nsis', 'msi') -contains $p.typ
    Show-FriendRules
    $script:loading = $false
}

function Get-ProjectFile($name) { Join-Path $projDir ((($name -replace '[\\/:*?"<>|]', '_')) + '.json') }

function Update-ProjList {
    $cur = $cmbProj.Text
    $script:loading = $true
    $cmbProj.Items.Clear()
    Get-ChildItem $projDir -Filter *.json | ForEach-Object { [void]$cmbProj.Items.Add($_.BaseName) }
    $cmbProj.Text = $cur
    $script:loading = $false
}

function Save-Project {
    Read-UI
    if (-not $script:proj.name) { [void][System.Windows.Forms.MessageBox]::Show('Bitte oben einen Programmnamen eingeben.', 'Speichern'); return $false }
    ConvertTo-Json -InputObject $script:proj -Depth 5 | Set-Content (Get-ProjectFile $script:proj.name) -Encoding UTF8
    Update-ProjList
    Set-Status "Gespeichert: $($script:proj.name)"
    $true
}

function Open-Project($name) {
    $f = Get-ProjectFile $name
    if (-not (Test-Path $f)) { return }
    $j = Get-Content $f -Raw | ConvertFrom-Json
    $p = New-Project
    foreach ($k in @('name', 'archiv', 'passwort', 'installer', 'typ', 'parameter', 'installOrdner', 'uebergeben', 'vExe', 'vName', 'hashFuer', 'hash')) {
        if ($null -ne $j.$k) { $p[$k] = $j.$k }
    }
    foreach ($r in @($j.regeln)) { if ($r) { [void]$p.regeln.Add(@{ freund = $r.freund; quelle = $r.quelle; ziel = [string]$r.ziel }) } }
    $script:proj = $p
    Write-UI
    Set-Status "Geladen: $name"
}

function Save-Friends { ConvertTo-Json -InputObject @($lstF.Items | ForEach-Object { [string]$_ }) | Set-Content $friendsFile -Encoding UTF8 }

function Test-Project {
    Read-UI
    $p = $script:proj
    if (-not $p.name) { return 'Bitte oben einen Programmnamen eingeben.' }
    if (-not $p.archiv -or -not (Test-Path -LiteralPath $p.archiv)) { return 'Das Archiv wurde nicht gefunden.' }
    if (-not (Test-Portable $p.typ) -and -not $p.installer) { return 'Bitte die Installer-Datei im Archiv auswählen.' }
    if ((Test-Portable $p.typ) -and -not $p.installOrdner) { return 'Bei Portable muss ein Zielordner angegeben werden, z.B. {Games}\' + $p.name }
    ''
}

function Test-Portable($code) { @('portable', 'none') -contains $code }

# Prüfsumme nur neu berechnen, wenn sich das Archiv geändert hat
function Get-ArchiveHash {
    $p = $script:proj
    $fi = Get-Item -LiteralPath $p.archiv
    $key = "$($fi.FullName)|$($fi.Length)|$($fi.LastWriteTimeUtc.Ticks)"
    if ($p.hashFuer -ne $key -or -not $p.hash) {
        $p.hash = Get-HashWithProgress $fi.FullName { param($pct) Set-Status "Berechne Prüfsumme... $pct %" }
        $p.hashFuer = $key
        [void](Save-Project)
    }
    $p.hash
}

# Paket = kleine .blip.zip (Anleitung + UnRAR). Das große Archiv wird NICHT hineinkopiert,
# sondern per Blip daneben mitgeschickt.
function New-Package($friend, $outFile, $hash) {
    $p = $script:proj
    $inst = ''; if (-not (Test-Portable $p.typ)) { $inst = $p.installer }
    $m = [ordered]@{
        format           = 1
        name             = $p.name
        von              = $env:USERNAME
        fuer             = $friend
        erstellt         = (Get-Date -Format 'dd.MM.yyyy HH:mm')
        archiv           = [IO.Path]::GetFileName($p.archiv)
        sha256           = $hash
        groesse          = (Get-Item -LiteralPath $p.archiv).Length
        archivExtern     = $true
        passwort        = [string]$p.passwort
        entpacker        = ''
        installer        = $inst
        installerTyp     = $p.typ
        parameter        = $p.parameter
        installOrdner    = $p.installOrdner
        ordnerUebergeben = [bool]$p.uebergeben
        verknuepfung     = [ordered]@{ exe = $p.vExe; name = $p.vName }
        online           = [ordered]@{ url = $script:online.firebaseUrl; key = $script:online.firebaseKey }
        verschieben      = @($p.regeln | Where-Object { $_.freund -eq $friend } | ForEach-Object { [ordered]@{ quelle = $_.quelle; ziel = $_.ziel } })
    }
    # UnRAR.exe mitschicken, damit der Freund kein WinRAR braucht (UnRAR ist frei weitergebbar)
    $unrar = $null
    if ($p.archiv -match '\.rar$') { $unrar = Get-UnrarPath; if ($unrar) { $m.entpacker = 'tools/UnRAR.exe' } }
    $json = ConvertTo-Json -InputObject $m -Depth 6
    if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force }
    $z = [IO.Compression.ZipFile]::Open($outFile, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $e = $z.CreateEntry('blip-paket.json')
        $w = New-Object IO.StreamWriter($e.Open(), (New-Object Text.UTF8Encoding $false))
        $w.Write($json); $w.Close()
        if ($unrar) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $unrar, 'tools/UnRAR.exe') }
    } finally { $z.Dispose() }
}

function Get-PackageName($friend) { (($script:proj.name + '_' + $friend) -replace '[\\/:*?"<>|\s]', '_') + '.blip.zip' }

# ---------------------------------------------------------------- Ereignisse
$cmbType.Add_SelectedIndexChanged({
    if ($script:loading) { return }
    $tv = $types[[string]$cmbType.SelectedItem]
    $txtParam.Text = $tv[1]
    $cmbInst.Enabled = -not (Test-Portable $tv[0])
    $chkPass.Enabled = @('inno', 'nsis', 'msi') -contains $tv[0]
    if ((Test-Portable $tv[0]) -and -not $txtDir.Text.Trim()) {
        $n = $cmbProj.Text.Trim(); if (-not $n) { $n = 'Spiel' }
        $txtDir.Text = '{Games}\' + ($n -replace '[\\/:*?"<>|]', '_')
    }
})

$btnArch.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog
    $d.Filter = 'Archive (*.rar;*.zip;*.7z)|*.rar;*.zip;*.7z|Alle Dateien|*.*'
    if ($d.ShowDialog() -eq 'OK') {
        $txtArch.Text = $d.FileName
        Update-ArchiveList
        if ($cmbInst.Items.Count -gt 0 -and -not $cmbInst.Text) { $cmbInst.SelectedIndex = 0 }
        if (-not $cmbProj.Text) { $cmbProj.Text = [IO.Path]::GetFileNameWithoutExtension($d.FileName) }
    }
})

$chkPw.Add_CheckedChanged({ $txtPw.UseSystemPasswordChar = -not $chkPw.Checked })
$txtPw.Add_Leave({ if (-not $script:loading) { $keep = $cmbInst.Text; Update-ArchiveList; $cmbInst.Text = $keep } })

$lstA.Add_DoubleClick({
    if (-not $script:currentFriend) { [void][System.Windows.Forms.MessageBox]::Show('Bitte zuerst links einen Freund auswählen.', 'Regel'); return }
    $s = [string]$lstA.SelectedItem
    if (-not $s -or $s.StartsWith('(')) { return }
    [void]$grid.Rows.Add($s.TrimEnd('/'), '')
})

$btnRDel.Add_Click({
    foreach ($row in @($grid.SelectedCells | ForEach-Object { $_.OwningRow } | Select-Object -Unique)) {
        if (-not $row.IsNewRow) { $grid.Rows.Remove($row) }
    }
})

$btnRAll.Add_Click({
    if (-not $script:currentFriend) { return }
    Save-GridToProject
    $src = @($script:proj.regeln | Where-Object { $_.freund -eq $script:currentFriend })
    $ans = [System.Windows.Forms.MessageBox]::Show("Die Regeln von $($script:currentFriend) für ALLE Freunde übernehmen? Deren eigene Regeln werden ersetzt.", 'Übernehmen', 'YesNo', 'Question')
    if ($ans -ne 'Yes') { return }
    $script:proj.regeln = New-Object System.Collections.ArrayList
    foreach ($f in $lstF.Items) { foreach ($r in $src) { [void]$script:proj.regeln.Add(@{ freund = [string]$f; quelle = $r.quelle; ziel = $r.ziel }) } }
    Set-Status 'Regeln für alle Freunde übernommen (noch speichern).'
})

$lstF.Add_SelectedIndexChanged({
    Save-GridToProject
    $script:currentFriend = [string]$lstF.SelectedItem
    if (-not $script:currentFriend) { $script:currentFriend = $null }
    Show-FriendRules; Update-FriendInfo
})

$btnFAdd.Add_Click({
    $n = $txtF.Text.Trim()
    if (-not $n -or $lstF.Items.Contains($n)) { return }
    [void]$lstF.Items.Add($n); $txtF.Clear(); Save-Friends
    $lstF.SelectedItem = $n
})
$txtF.Add_KeyDown({ if ($_.KeyCode -eq 'Enter') { $btnFAdd.PerformClick(); $_.SuppressKeyPress = $true } })

$btnFDel.Add_Click({
    $n = [string]$lstF.SelectedItem; if (-not $n) { return }
    $ans = [System.Windows.Forms.MessageBox]::Show("'$n' aus der Freundesliste entfernen?", 'Entfernen', 'YesNo', 'Question')
    if ($ans -ne 'Yes') { return }
    $script:currentFriend = $null
    $lstF.Items.Remove($n); Save-Friends; Show-FriendRules
})

$cmbProj.Add_SelectedIndexChanged({
    if ($script:loading -or $cmbProj.SelectedIndex -lt 0) { return }
    Open-Project ([string]$cmbProj.SelectedItem)
})

$btnNew.Add_Click({ $script:proj = New-Project; Write-UI; Set-Status 'Neues Programm' })
$btnSave.Add_Click({ [void](Save-Project) })
$btnDel.Add_Click({
    $n = $cmbProj.Text.Trim(); $f = Get-ProjectFile $n
    if (-not $n -or -not (Test-Path $f)) { return }
    $ans = [System.Windows.Forms.MessageBox]::Show("Programm '$n' (nur die Einstellungen) löschen?", 'Löschen', 'YesNo', 'Question')
    if ($ans -ne 'Yes') { return }
    Remove-Item $f; $script:proj = New-Project; Write-UI; Update-ProjList
})

$btnBuild.Add_Click({
    $err = Test-Project; if ($err) { [void][System.Windows.Forms.MessageBox]::Show($err, 'Paket bauen'); return }
    $f = $script:currentFriend
    if (-not $f) { [void][System.Windows.Forms.MessageBox]::Show('Bitte links einen Freund auswählen.', 'Paket bauen'); return }
    [void](Save-Project)
    $d = New-Object System.Windows.Forms.SaveFileDialog
    $d.Filter = 'Blip-Paket (*.blip.zip)|*.blip.zip'; $d.FileName = Get-PackageName $f
    $d.InitialDirectory = Split-Path $script:proj.archiv   # neben das Archiv -> in Blip beide zusammen auswählen
    if ($d.ShowDialog() -ne 'OK') { return }
    $form.Cursor = 'WaitCursor'
    try {
        $hash = Get-ArchiveHash
        New-Package $f $d.FileName $hash
        Set-Status "Fertig: $([IO.Path]::GetFileName($d.FileName))"
        Start-Process explorer.exe "/select,`"$($d.FileName)`""
        [void][System.Windows.Forms.MessageBox]::Show("Schicke $f per Blip BEIDE Dateien:`n`n  1. $([IO.Path]::GetFileName($d.FileName))`n  2. $([IO.Path]::GetFileName($script:proj.archiv))`n`n(Das Archiv liegt in $(Split-Path $script:proj.archiv))", 'Paket fertig', 'OK', 'Information')
    } catch { [void][System.Windows.Forms.MessageBox]::Show("Fehler: $($_.Exception.Message)", 'Paket bauen', 'OK', 'Error') }
    finally { $form.Cursor = 'Default' }
})

$btnBuildAll.Add_Click({
    $err = Test-Project; if ($err) { [void][System.Windows.Forms.MessageBox]::Show($err, 'Pakete bauen'); return }
    if ($lstF.Items.Count -eq 0) { return }
    [void](Save-Project)
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = 'Ordner für die Pakete wählen'
    $d.SelectedPath = Split-Path $script:proj.archiv
    if ($d.ShowDialog() -ne 'OK') { return }
    $form.Cursor = 'WaitCursor'
    try {
        $hash = Get-ArchiveHash
        foreach ($f in $lstF.Items) {
            Set-Status "Baue Paket für $f..."
            New-Package ([string]$f) (Join-Path $d.SelectedPath (Get-PackageName ([string]$f))) $hash
        }
        Set-Status "$($lstF.Items.Count) Pakete erstellt."
        Start-Process explorer.exe $d.SelectedPath
        [void][System.Windows.Forms.MessageBox]::Show("Schicke jedem Freund per Blip sein eigenes Paket (Name_Freund.blip.zip) UND das Archiv $([IO.Path]::GetFileName($script:proj.archiv)).", 'Pakete fertig', 'OK', 'Information')
    } catch { [void][System.Windows.Forms.MessageBox]::Show("Fehler: $($_.Exception.Message)", 'Pakete bauen', 'OK', 'Error') }
    finally { $form.Cursor = 'Default' }
})

# ---------------------------------------------------------------- Start
if (Test-Path $friendsFile) {
    try { $fnames = Get-Content $friendsFile -Raw | ConvertFrom-Json; foreach ($n in @($fnames)) { if ($n) { [void]$lstF.Items.Add([string]$n) } } } catch {}
}
Update-ProjList
Write-UI
# ---------------------------------------------------------------- Online-Status der Freunde
$script:status = @{}
function Format-Ago([double]$sec) {
    if ($sec -lt 90) { return 'gerade eben' }
    if ($sec -lt 3600) { return "vor $([int]($sec / 60)) Min." }
    if ($sec -lt 86400) { return "vor $([int]($sec / 3600)) Std." }
    "vor $([int]($sec / 86400)) Tagen"
}
function Get-FriendState([string]$n) {
    $s = $script:status[$n]
    if (-not $s) { return @{ On = $false; Known = $false; S = $null; Age = 0 } }
    $age = ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - [double]$s.seen) / 1000
    @{ On = ([bool]$s.online -and $age -lt 90); Known = $true; S = $s; Age = $age }
}
$script:GetFriendInfo = {
    param($n)
    $st = Get-FriendState $n
    if (-not $st.Known) { return @{ Dot = $T.Border; Sub = 'noch nie online' } }
    if ($st.On) {
        $sub = 'online'; if ($st.S.state -and $st.S.state -ne 'bereit') { $sub = [string]$st.S.state }
        return @{ Dot = $T.Good; Sub = "$sub  ·  v$($st.S.version)" }
    }
    @{ Dot = $T.Muted; Sub = 'offline  ·  ' + (Format-Ago $st.Age) }
}
function Update-FriendInfo {
    $n = [string]$lstF.SelectedItem
    if (-not $n) { $lblFInfo.Text = ''; return }
    $st = Get-FriendState $n
    if (-not $st.Known) { $lblFInfo.Text = "$n hat den Empfänger noch nicht gestartet oder noch kein Paket von dir bekommen."; return }
    $s = $st.S
    $l = if ($st.On) { "● Online" } else { "○ Offline (" + (Format-Ago $st.Age) + ")" }
    $l += "  ·  v$($s.version)"; if ($s.admin) { $l += '  ·  Admin' }
    $inst = @($s.installed | Where-Object { $_ })
    if ($inst.Count -gt 0) { $l += "`nInstalliert: " + ($inst -join ', ') } else { $l += "`nNoch nichts installiert" }
    $lblFInfo.Text = $l
}
function Update-Status {
    $o = $script:online
    if (-not $o.firebaseUrl -or -not $o.firebaseKey) { $lblOnlineCount.Text = '○  Online-Status aus'; Set-HeaderLayout; return }
    try { $res = Invoke-RestMethod -Uri "$($o.firebaseUrl.TrimEnd('/'))/$($o.firebaseKey)/status.json" -TimeoutSec 5 -UseBasicParsing }
    catch { $lblOnlineCount.Text = '●  Keine Verbindung'; $lblOnlineCount.ForeColor = $T.Warn; Set-HeaderLayout; return }
    $new = @{}
    if ($res) { foreach ($pp in $res.PSObject.Properties) { if ($pp.Value.name) { $new[[string]$pp.Value.name] = $pp.Value } } }
    $script:status = $new
    $on = @($lstF.Items | Where-Object { (Get-FriendState ([string]$_)).On }).Count
    $lblOnlineCount.Text = "●  $on von $($lstF.Items.Count) online"
    if ($on -gt 0) { $lblOnlineCount.ForeColor = $T.Good } else { $lblOnlineCount.ForeColor = $T.Muted }
    $lstF.Invalidate(); Update-FriendInfo; Set-HeaderLayout
}
$statusTimer = New-Object System.Windows.Forms.Timer
$statusTimer.Interval = 15000
$statusTimer.Add_Tick({ Update-Status })

# ---------------------------------------------------------------- Kopfzeile: Status + Aktionen
$lblOnlineCount = New-Pill '○  ...' $T.Muted
$lblVer = New-Pill "v$AppVersion" $T.Muted
$btnSettings = New-Object System.Windows.Forms.Button; $btnSettings.Text = 'Einstellungen'; $btnSettings.Size = New-Object System.Drawing.Size(140, 36)
$btnPublish  = New-Object System.Windows.Forms.Button; $btnPublish.Text = 'Update veröffentlichen'; $btnPublish.Size = New-Object System.Drawing.Size(200, 36)
$btnInstaller = New-Object System.Windows.Forms.Button; $btnInstaller.Text = 'Installer bauen'; $btnInstaller.Size = New-Object System.Drawing.Size(150, 36)
$header.Controls.AddRange(@($lblOnlineCount, $lblVer, $btnInstaller, $btnPublish, $btnSettings))
function Set-HeaderLayout {
    $x = $header.ClientSize.Width - 22
    foreach ($c in @($btnSettings, $btnPublish, $btnInstaller)) { $x -= $c.Width; $c.Location = New-Object System.Drawing.Point($x, 25); $x -= 8 }
    $x -= 8
    foreach ($c in @($lblVer, $lblOnlineCount)) { $x -= $c.Width; $c.Location = New-Object System.Drawing.Point($x, 29); $x -= 8 }
}
$header.Add_Resize({ Set-HeaderLayout })

function Test-Repo {
    $d = $script:online.repoDir
    if ($d -and (Test-Path (Join-Path $d 'app\BlipEmpfaenger.ps1')) -and (Test-Path (Join-Path $d '.git'))) { return $true }
    [void][System.Windows.Forms.MessageBox]::Show('Bitte in den Einstellungen den Projektordner (das Git-Repository mit app\ und build\) angeben.', 'Projektordner fehlt', 'OK', 'Warning')
    $false
}

# Neue Version auf GitHub veröffentlichen -> alle Empfänger aktualisieren sich automatisch
$btnPublish.Add_Click({
    if (-not (Test-Repo)) { return }
    $d = $script:online.repoDir
    $cur = (Get-Content (Join-Path $d 'app\version.txt') -Raw).Trim()
    $v = [version]$cur; $next = "$($v.Major).$($v.Minor).$($v.Build + 1)"
    Add-Type -AssemblyName Microsoft.VisualBasic
    $new = [Microsoft.VisualBasic.Interaction]::InputBox("Aktuelle Version: $cur`n`nNeue Version (alle Freunde bekommen sie automatisch):", 'Update veröffentlichen', $next)
    if (-not $new) { return }
    try { if (-not (Test-NewerVersion $new $cur)) { throw 'Die neue Version muss größer sein als die aktuelle.' } } catch { [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Update', 'OK', 'Warning'); return }
    $form.Cursor = 'WaitCursor'
    try {
        [IO.File]::WriteAllText((Join-Path $d 'app\version.txt'), $new)
        $files = [ordered]@{}
        foreach ($f in 'BlipEmpfaenger.ps1', 'BlipAdmin.ps1', 'logo.png') { if (Test-Path (Join-Path $d "app\$f")) { $files[$f] = (Get-FileHash -LiteralPath (Join-Path $d "app\$f") -Algorithm SHA256).Hash } }
        $vj = ConvertTo-Json -InputObject ([ordered]@{ version = $new; datum = (Get-Date -Format 'yyyy-MM-dd HH:mm'); files = $files }) -Depth 4
        [IO.File]::WriteAllText((Join-Path $d 'version.json'), $vj, (New-Object Text.UTF8Encoding $false))
        $out = @()
        $out += & git -C $d add -A 2>&1
        $out += & git -C $d commit -m "Version $new" 2>&1
        $out += & git -C $d push origin HEAD:main 2>&1
        if ($LASTEXITCODE -ne 0) { throw ("git push fehlgeschlagen:`n" + (($out | Select-Object -Last 8) -join "`n")) }
        Set-Status "Version $new veröffentlicht."
        [void][System.Windows.Forms.MessageBox]::Show("Version $new ist online. Deine Freunde bekommen sie beim nächsten Start (oder spätestens nach 30 Minuten) automatisch.", 'Update veröffentlicht', 'OK', 'Information')
    } catch { [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Update', 'OK', 'Error') }
    finally { $form.Cursor = 'Default' }
})

# Installer neu bauen (dist\BlipEmpfaenger-Setup.exe und dist\BlipAdmin-Setup.exe)
$btnInstaller.Add_Click({
    if (-not (Test-Repo)) { return }
    $d = $script:online.repoDir
    $form.Cursor = 'WaitCursor'; Set-Status 'Baue Installer...'
    try { $null = & (Join-Path $d 'build\Build.ps1') *>&1 }
    catch { $form.Cursor = 'Default'; [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Installer bauen', 'OK', 'Error'); return }
    $form.Cursor = 'Default'
    Set-Status 'Installer fertig.'
    Start-Process explorer.exe (Join-Path $d 'dist')
})

# Einstellungen
$btnSettings.Add_Click({
    $f = New-Object System.Windows.Forms.Form
    $f.Text = 'Einstellungen'; $f.FormBorderStyle = 'FixedDialog'; $f.MaximizeBox = $false; $f.MinimizeBox = $false
    $f.ClientSize = New-Object System.Drawing.Size(620, 330); $f.StartPosition = 'CenterParent'
    Set-DarkWindow $f
    $grp = New-Object System.Windows.Forms.GroupBox; $grp.Text = 'Online'; $grp.Location = New-Object System.Drawing.Point(16, 16); $grp.Size = New-Object System.Drawing.Size(588, 250)
    $f.Controls.Add($grp)
    $fields = @(@('firebaseUrl', 'Firebase-Datenbank'), @('firebaseKey', 'Geheimer Schlüssel'), @('repoUrl', 'GitHub-Repository'), @('repoDir', 'Projektordner'))
    $boxes = @{}; $y = 40
    foreach ($fd in $fields) {
        $l = New-Object System.Windows.Forms.Label; $l.Text = $fd[1]; $l.AutoSize = $true; $l.Location = New-Object System.Drawing.Point(16, ($y + 4)); $l.ForeColor = $T.Muted
        $tb = New-Object System.Windows.Forms.TextBox; $tb.Location = New-Object System.Drawing.Point(170, $y); $tb.Width = 400; $tb.Text = $script:online.($fd[0])
        if ($fd[0] -eq 'firebaseKey') { $tb.ReadOnly = $true }
        $grp.Controls.AddRange(@($l, $tb)); $boxes[$fd[0]] = $tb; $y += 44
    }
    $hint = New-Object System.Windows.Forms.Label; $hint.AutoSize = $false; $hint.Location = New-Object System.Drawing.Point(16, $y); $hint.Size = New-Object System.Drawing.Size(556, 36)
    $hint.ForeColor = $T.Muted; $hint.Font = $fontSmall; $hint.Text = 'Der Schlüssel ist in den Firebase-Regeln eingetragen und steckt in jedem Paket. Er landet nie auf GitHub.'
    $grp.Controls.Add($hint)
    $ok = New-Object System.Windows.Forms.Button; $ok.Text = 'Speichern'; $ok.Size = New-Object System.Drawing.Size(140, 38); $ok.Location = New-Object System.Drawing.Point(464, 280)
    $cn = New-Object System.Windows.Forms.Button; $cn.Text = 'Abbrechen'; $cn.Size = New-Object System.Drawing.Size(120, 38); $cn.Location = New-Object System.Drawing.Point(336, 280)
    $f.Controls.AddRange(@($ok, $cn))
    Format-Button $ok 'primary' $Ico.Save
    Set-Theme $f
    $ok.Add_Click({ foreach ($k in $boxes.Keys) { $script:online.$k = $boxes[$k].Text.Trim() }; Save-Online; $f.Close(); Update-Status })
    $cn.Add_Click({ $f.Close() })
    [void]$f.ShowDialog($form)
})

# Eigenes Update (nur in der installierten Version)
function Invoke-AdminUpdate {
    $info = Get-UpdateInfo
    if (-not $info) { return }
    $lblVer.Text = "Update auf v$($info.version)..."; $lblVer.ForeColor = $T.Warn; Set-HeaderLayout; [System.Windows.Forms.Application]::DoEvents()
    try { Install-AppUpdate $info @('BlipAdmin.ps1', 'logo.png'); Restart-App }
    catch { $lblVer.Text = "v$AppVersion"; $lblVer.ForeColor = $T.Muted; Set-HeaderLayout }
}

$form.Add_Shown({
    $split.SplitterDistance = [int]($split.Width * 0.4)
    Set-HeaderLayout; Update-Status; $statusTimer.Start()
    Invoke-AdminUpdate
})
$form.Add_FormClosing({ $statusTimer.Stop() })

# Design anwenden
Format-Button $btnBuild 'primary' $Ico.Package; Format-Button $btnBuildAll 'normal' $Ico.Package
Format-Button $btnDel 'danger' $Ico.Delete; Format-Button $btnRDel 'danger' $Ico.Delete; Format-Button $btnFDel 'danger' $Ico.Delete
Format-Button $btnNew 'normal' $Ico.New; Format-Button $btnSave 'normal' $Ico.Save; Format-Button $btnFAdd 'normal' $Ico.Add
Format-Button $btnArch 'normal' $Ico.Browse; Format-Button $btnRAll 'normal' $Ico.Copy
Format-Button $btnSettings 'normal' $Ico.Settings; Format-Button $btnPublish 'primary' $Ico.Upload; Format-Button $btnInstaller 'normal' $Ico.Build
Set-Theme $form
[void]$form.ShowDialog()
