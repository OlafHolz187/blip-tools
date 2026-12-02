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
