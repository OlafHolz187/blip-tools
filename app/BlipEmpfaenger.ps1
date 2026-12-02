# Blip Empfänger - empfangene Blip-Pakete entpacken, installieren (oder portable in den Games-Ordner legen),
# Dateien verschieben und Desktop-Verknüpfung anlegen.
# Start: über BlipEmpfaenger.exe (Installer: BlipEmpfaenger-Setup.exe)
param([string]$BlipMode, [string]$BlipArg, [string]$TestPaket, [string]$TestGames, [string]$TestZiel, [switch]$OhneAdmin)   # nur zum Testen: Paket ohne Fenster installieren

# Mit Adminrechten nur zum Ersetzen der Update-Dateien gestartet:
if ($BlipMode -eq 'applyupdate' -and $BlipArg -and (Test-Path -LiteralPath $BlipArg)) {
    try { Get-ChildItem -LiteralPath $BlipArg -File | ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination (Join-Path $PSScriptRoot $_.Name) -Force } } catch {}
    exit
}

# Als Administrator neu starten (für Installation nach "Programme")
if (-not $TestPaket -and -not $OhneAdmin) {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        # Über die installierte EXE mit Adminrechten neu starten (falls vorhanden)
        $exe = Join-Path (Split-Path $PSScriptRoot) 'BlipEmpfaenger.exe'
        if (Test-Path $exe) {
            try { Start-Process -FilePath $exe -Verb RunAs; return } catch { }   # UAC abgelehnt -> ohne Adminrechte weiter
        }
    }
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


$cfgDir   = Join-Path $env:APPDATA 'BlipEmpfaenger'
$cfgFile  = Join-Path $cfgDir 'einstellungen.json'
$doneFile = Join-Path $cfgDir 'installiert.json'
New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null

$defaultGames = 'C:\Games'; if (Test-Path 'D:\Games') { $defaultGames = 'D:\Games' }
$cfg = [pscustomobject]@{ Ordner = (Join-Path $env:USERPROFILE 'Downloads'); Games = $defaultGames; Loeschen = $false; Name = ''; OnlineUrl = ''; OnlineKey = '' }
if (Test-Path $cfgFile) {
    try {
        $j = Get-Content $cfgFile -Raw | ConvertFrom-Json
        if ($j.Ordner) { $cfg.Ordner = $j.Ordner }
        if ($j.Games) { $cfg.Games = $j.Games }
        if ($null -ne $j.Loeschen) { $cfg.Loeschen = [bool]$j.Loeschen }
        foreach ($k in 'Name', 'OnlineUrl', 'OnlineKey') { if ($j.$k) { $cfg.$k = [string]$j.$k } }
    } catch {}
}
if ($TestGames) { $cfg.Games = $TestGames }
function Save-Config { $cfg | ConvertTo-Json | Set-Content $cfgFile -Encoding UTF8 }

$installed = @{}
if (Test-Path $doneFile) { try { $dkeys = Get-Content $doneFile -Raw | ConvertFrom-Json; foreach ($k in @($dkeys)) { if ($k) { $installed[[string]$k] = $true } } } catch {} }
function Save-Done { ConvertTo-Json -InputObject @($installed.Keys) | Set-Content $doneFile -Encoding UTF8 }

# Liste der installierten Programme (für den Online-Status)
$progFile = Join-Path $cfgDir 'programme.json'
$programs = New-Object System.Collections.ArrayList
if (Test-Path $progFile) { try { $plist = Get-Content $progFile -Raw | ConvertFrom-Json; foreach ($x in @($plist)) { if ($x) { [void]$programs.Add([string]$x) } } } catch {} }
function Add-Program([string]$n) { if ($n -and -not $programs.Contains($n)) { [void]$programs.Add($n); ConvertTo-Json -InputObject @($programs) | Set-Content $progFile -Encoding UTF8 } }

# ---------------------------------------------------------------- Online-Status (Firebase)
$script:stateText = 'bereit'
function Send-Status([string]$state) {
    if (-not $cfg.OnlineUrl -or -not $cfg.OnlineKey -or -not $cfg.Name) { return $false }
    $body = [ordered]@{
        name      = $cfg.Name
        version   = $AppVersion
        online    = ($state -ne 'offline')
        state     = $state
        seen      = @{ '.sv' = 'timestamp' }
        installed = @($programs)
        admin     = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    }
    $json = ConvertTo-Json -InputObject $body -Depth 4 -Compress
    $uri = "$($cfg.OnlineUrl.TrimEnd('/'))/$($cfg.OnlineKey)/status/$(Get-SafeKey $cfg.Name).json"
    try { Invoke-RestMethod -Method Put -Uri $uri -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 5 | Out-Null; return $true }
    catch { return $false }
}

# Übernimmt Name und Online-Zugang aus einem Paket (beim ersten Paket vom Admin)
function Update-OnlineFromManifest($m) {
    $changed = $false
    if ($m.online -and $m.online.url -and $m.online.key -and ($cfg.OnlineKey -ne [string]$m.online.key -or $cfg.OnlineUrl -ne [string]$m.online.url)) {
        $cfg.OnlineUrl = [string]$m.online.url; $cfg.OnlineKey = [string]$m.online.key; $changed = $true
    }
    if (-not $cfg.Name -and $m.fuer) { $cfg.Name = [string]$m.fuer; $changed = $true }
    if ($changed) { Save-Config }
    $changed
}

# ---------------------------------------------------------------- Anzeige-Helfer (funktionieren auch ohne Fenster)
$script:logBox = $null; $script:prog = $null; $script:progLabel = $null
function Write-Log($tv) {
    if ($script:logBox) { $script:logBox.AppendText("$tv`n"); $script:logBox.SelectionStart = $script:logBox.TextLength; $script:logBox.ScrollToCaret(); [System.Windows.Forms.Application]::DoEvents() }
    else { Write-Host $tv }
}
function Set-Progress($value, [string]$text) {
    if (-not $script:prog) { return }
    $o = $script:prog; $f = $script:progFill
    if ($null -eq $value) { $o.Visible = $false; $script:progLabel.Text = ''; [System.Windows.Forms.Application]::DoEvents(); return }
    $o.Visible = $true
    if ($value -lt 0) { $script:marq = ($script:marq + 12) % ($o.Width + 90); $f.Width = 90; $f.Left = $script:marq - 90 }
    else { $f.Left = 0; $f.Width = [int]($o.Width * [math]::Min(100, [math]::Max(0, [double]$value)) / 100) }
    $script:progLabel.Text = $text
    [System.Windows.Forms.Application]::DoEvents()
}
function Format-Size([double]$b) {
    if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) } else { '{0:N0} KB' -f ($b / 1KB) }
}

function Resolve-Placeholders([string]$s) {
    if (-not $s) { return '' }
    $map = [ordered]@{
        '{Games}'           = $cfg.Games
        '{ProgramFilesX86}' = ${env:ProgramFiles(x86)}
        '{ProgramFiles}'    = $env:ProgramFiles
        '{LocalAppData}'    = $env:LOCALAPPDATA
        '{AppData}'         = $env:APPDATA
        '{Desktop}'         = [Environment]::GetFolderPath('Desktop')
        '{Documents}'       = [Environment]::GetFolderPath('MyDocuments')
        '{UserProfile}'     = $env:USERPROFILE
    }
    foreach ($k in $map.Keys) { $s = $s -ireplace [regex]::Escape($k), ([string]$map[$k] -replace '\$', '$$$$') }
    [Environment]::ExpandEnvironmentVariables($s).TrimEnd('\')
}

# Startet ein Programm und wartet, ohne dass das Fenster einfriert
function Invoke-Wait($file, [string]$arguments, [bool]$hidden, [string]$what) {
    $sp = @{ FilePath = $file; PassThru = $true }
    if ($arguments) { $sp.ArgumentList = $arguments }
    if ($hidden) { $sp.WindowStyle = 'Hidden' }
    $p = Start-Process @sp
    $null = $p.Handle   # sonst ist ExitCode später leer
    $start = [DateTime]::Now
    while (-not $p.HasExited) {
        if ($what) { Set-Progress -1 ("$what  " + ([DateTime]::Now - $start).ToString('mm\:ss')) }
        [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 200
    }
    $p.ExitCode
}

function Get-HashWithProgress($path) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($path)
    $buf = New-Object byte[] (8MB); $total = [math]::Max([long]1, [long]$fs.Length); $done = 0; $last = [DateTime]::Now
    try {
        while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
            [void]$sha.TransformBlock($buf, 0, $n, $null, 0); $done += $n
            if (([DateTime]::Now - $last).TotalMilliseconds -gt 250) {
                $pct = [int](100 * $done / $total); Set-Progress $pct "Prüfe Datei... $pct %"; $last = [DateTime]::Now
            }
        }
        [void]$sha.TransformFinalBlock($buf, 0, 0)
        ([BitConverter]::ToString($sha.Hash) -replace '-', '')
    } finally { $fs.Dispose(); $sha.Dispose() }
}

# ---------------------------------------------------------------- Paket lesen
function Read-Manifest($zipPath) {
    try {
        $z = [IO.Compression.ZipFile]::OpenRead($zipPath)
        try {
            $e = $z.GetEntry('blip-paket.json'); if (-not $e) { return $null }
            $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8)
            $tv = $sr.ReadToEnd(); $sr.Close()
            $m = $tv | ConvertFrom-Json
            $inside = [bool]($m.archiv -and $z.GetEntry([string]$m.archiv))
            $m | Add-Member -NotePropertyName _imPaket -NotePropertyValue $inside -Force
            return $m
        } finally { $z.Dispose() }
    } catch { return $null }   # z.B. Blip schreibt die Datei noch
}

# Sucht das separat geschickte Archiv neben dem Paket. Ergebnis: @{ Path; Ready; Status }
function Find-Archive($pkgPath, $m) {
    if ($m._imPaket) { return @{ Path = $null; Ready = $true; Status = '' } }
    $dir = Split-Path $pkgPath
    $want = [long]$m.groesse
    $p = Join-Path $dir ([string]$m.archiv)
    if (-not (Test-Path -LiteralPath $p)) {
        # Blip benennt doppelte Dateien evtl. um ("Name (1).rar") -> über die Größe finden
        $ext = [IO.Path]::GetExtension([string]$m.archiv)
        $c = Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq $ext -and $_.Length -eq $want } | Select-Object -First 1
        if ($c) { $p = $c.FullName } else { return @{ Path = $null; Ready = $false; Status = "warte auf $($m.archiv)" } }
    }
    $len = (Get-Item -LiteralPath $p).Length
    if ($want -gt 0 -and $len -lt $want) {
        return @{ Path = $p; Ready = $false; Status = ('empfange... {0:N0} %' -f (100 * $len / $want)) }
    }
    @{ Path = $p; Ready = $true; Status = '' }
}

# ---------------------------------------------------------------- Entpacken
function Expand-BlipArchive($archive, $dest, [string]$pw, $bundledUnrar) {
    New-Item -ItemType Directory -Force -Path $dest | Out-Null
    $ext = [IO.Path]::GetExtension($archive).ToLower()
    $what = 'Entpacke...'
    if ($ext -eq '.zip' -and -not $pw) {
        $rc = Invoke-Wait (Join-Path $env:SystemRoot 'System32\tar.exe') "-xf `"$archive`" -C `"$dest`"" $true $what
        if ($rc -eq 0) { return $true }
        try { [IO.Compression.ZipFile]::ExtractToDirectory($archive, $dest); return $true }
        catch { Write-Log "  ZIP-Fehler: $($_.Exception.Message)" }
    }
    $pwArg = '-p-'; if ($pw) { $pwArg = "-p$pw" }
    $pwArg = '"' + ($pwArg -replace '"', '\"') + '"'

    # .rar: mitgeschicktes UnRAR, dann installiertes WinRAR
    if ($ext -eq '.rar') {
        $unrars = @($bundledUnrar, "$env:ProgramFiles\WinRAR\UnRAR.exe", "${env:ProgramFiles(x86)}\WinRAR\UnRAR.exe") | Where-Object { $_ -and (Test-Path $_) }
        foreach ($u in $unrars) {
            $rc = Invoke-Wait $u "x -y -c- $pwArg `"$archive`" `"$dest\\`"" $true $what
            if ($rc -eq 0) { return $true }
            if ($rc -eq 11 -or $rc -eq 3) { Write-Log '  Passwort falsch oder Archiv beschädigt!'; return $false }
            if ($rc -eq 5) { Write-Log '  Fehler beim Schreiben - ist die Festplatte voll?'; return $false }
            Write-Log "  UnRAR-Fehler (Code $rc)"
        }
    }
    # 7-Zip (rar, zip, 7z - auch mit Passwort)
    $7z = @("$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($7z -and (Invoke-Wait $7z "x -y $pwArg `"-o$dest`" `"$archive`"" $true $what) -eq 0) { return $true }
    # Windows-eigenes tar (kann keine verschlüsselten rar)
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if ($ext -ne '.zip' -and (Test-Path $tar)) {
        $tArgs = "-xf `"$archive`" -C `"$dest`""
        if ($pw) { $tArgs = "--passphrase `"$($pw -replace '"', '\"')`" " + $tArgs }
        if ((Invoke-Wait $tar $tArgs $true $what) -eq 0) { return $true }
    }
    $false
}

# ---------------------------------------------------------------- Installieren / Verschieben
$uninstRoots = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
                 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
                 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
function Get-UninstallKeys { foreach ($r in $uninstRoots) { Get-ChildItem $r -ErrorAction SilentlyContinue | ForEach-Object { $_.PSPath } } }
function Find-NewInstallDir($before) {
    foreach ($k in @(Get-UninstallKeys | Where-Object { $before -notcontains $_ })) {
        $p = Get-ItemProperty $k -ErrorAction SilentlyContinue
        if ($p.InstallLocation -and (Test-Path $p.InstallLocation)) { return $p.InstallLocation.Trim('"').TrimEnd('\') }
        if ($p.DisplayIcon) {
            $ic = ($p.DisplayIcon -split ',')[0].Trim('"')
            if (Test-Path $ic) { return (Split-Path $ic) }
        }
    }
    ''
}

# Verschiebt (oder kopiert bei $keep) eine Datei/einen Ordner in $dstDir und führt Ordner zusammen.
# Auf demselben Laufwerk wird nur umbenannt -> auch 13 GB gehen sofort.
function Move-Merge($srcItem, $dstDir, [bool]$keep) {
    $target = Join-Path $dstDir (Split-Path $srcItem -Leaf)
    $sameDrive = [IO.Path]::GetPathRoot($srcItem) -eq [IO.Path]::GetPathRoot($dstDir)
    if (Test-Path -LiteralPath $srcItem -PathType Container) {
        if (-not $keep -and $sameDrive -and -not (Test-Path -LiteralPath $target)) {
            Move-Item -LiteralPath $srcItem -Destination $target; return
        }
        $mv = ''; if (-not $keep) { $mv = ' /MOVE' }
        $rc = Invoke-Wait 'robocopy.exe' "`"$srcItem`" `"$target`" /E /IS /IT$mv /R:1 /W:1 /NFL /NDL /NJH /NJS /NP" $true 'Kopiere Dateien...'
        if ($rc -ge 8) { throw "Kopieren fehlgeschlagen: $srcItem" }
    } else {
        if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Force }
        if ($keep) { Copy-Item -LiteralPath $srcItem -Destination $target } else { Move-Item -LiteralPath $srcItem -Destination $target }
    }
}

function Get-RuleSource($rule) {
    $src = ([string]$rule.quelle -replace '/', '\').Trim('\')
    $co = $false
    if ($src -eq '*') { $co = $true; $src = '' }
    elseif ($src.EndsWith('\*')) { $co = $true; $src = $src.Substring(0, $src.Length - 2) }
    @{ Src = $src; ContentsOnly = $co }
}

function Invoke-MoveRule($rule, $root, $instDir, [bool]$keep) {
    $s = Get-RuleSource $rule
    $rootFull = [IO.Path]::GetFullPath($root)
    $srcFull = $rootFull
    if ($s.Src) { $srcFull = [IO.Path]::GetFullPath((Join-Path $rootFull $s.Src)) }
    if (-not $srcFull.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) { throw "Ungültiger Pfad im Paket: $($rule.quelle)" }
    if (-not (Test-Path -LiteralPath $srcFull)) { Write-Log "  ! nicht im Archiv gefunden: $($rule.quelle)"; return }

    $tv = Resolve-Placeholders ([string]$rule.ziel)
    if (-not $tv) { $dst = $instDir }
    elseif ([IO.Path]::IsPathRooted($tv)) { $dst = $tv }
    else { $dst = Join-Path $instDir $tv }
    New-Item -ItemType Directory -Force -Path $dst | Out-Null

    if ($s.ContentsOnly) { foreach ($c in @(Get-ChildItem -LiteralPath $srcFull -Force)) { Move-Merge $c.FullName $dst $keep } }
    else { Move-Merge $srcFull $dst $keep }
    Write-Log "  OK  $($rule.quelle)  ->  $dst"
}

function Test-Portable($m) { @('portable', 'none') -contains [string]$m.installerTyp }

# Kann der Empfänger den Zielordner selbst wählen? (Portable immer, Setups nur wenn der Installer einen Ordner annimmt)
function Test-CanChangeDir($m) { (Test-Portable $m) -or (@('inno', 'nsis', 'msi') -contains [string]$m.installerTyp) }

# Zielordner: eigene Wahl des Empfängers oder Vorgabe aus dem Paket
function Get-TargetDir($m, [string]$override) {
    if ($override -and (Test-CanChangeDir $m)) { return $override.TrimEnd('\') }
    Resolve-Placeholders ([string]$m.installOrdner)
}

function Get-PlanText($m, [string]$override) {
    $l = New-Object System.Collections.Generic.List[string]
    $l.Add("Paket:  $($m.name)")
    $l.Add("Von:    $($m.von)        Für: $($m.fuer)        Erstellt: $($m.erstellt)")
    $l.Add('')
    $n = 1
    $sz = ''; if ($m.groesse) { $sz = " ($(Format-Size $m.groesse))" }
    $l.Add("$n. '$($m.archiv)'$sz entpacken"); $n++
    $d = Get-TargetDir $m $override
    if (-not $d) { $d = '(wird nach der Installation erkannt)' }
    if (Test-Portable $m) { $l.Add("$n. Programm nach $d legen (portable, keine Installation)"); $n++ }
    else {
        if ($m.installer) { $l.Add("$n. '$($m.installer)' automatisch installieren"); $n++ }
        $l.Add("     Installationsordner: $d")
    }
    foreach ($r in @($m.verschieben)) {
        if (-not $r) { continue }
        $z = 'Programmordner'; if ($r.ziel) { $z = $r.ziel }
        $l.Add("$n. '$($r.quelle)'  ->  $z"); $n++
    }
    if ($m.verknuepfung -and $m.verknuepfung.exe) {
        $vn = $m.verknuepfung.name; if (-not $vn) { $vn = [IO.Path]::GetFileNameWithoutExtension($m.verknuepfung.exe) }
        $l.Add("$n. Desktop-Verknüpfung '$vn' anlegen")
    }
    $l -join "`r`n"
}

# Führt das komplette Paket aus. Gibt $true bei Erfolg zurück.
function Install-BlipPackage($pkgPath, $m, [bool]$interactive, [string]$override) {
    $portable = Test-Portable $m
    $instDir = Get-TargetDir $m $override
    $forceDir = [bool]($override -and (Test-CanChangeDir $m))
    $started = [DateTime]::Now

    # Arbeitsordner: bei Portable direkt neben dem Ziel (gleiches Laufwerk -> Verschieben geht sofort)
    $workBase = $env:TEMP
    if ($portable) {
        if (-not $instDir) { Write-Log 'FEHLER: Paket hat keinen Zielordner.'; return $false }
        $parent = Split-Path $instDir -Parent
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
        $workBase = $parent
    }
    $work = Join-Path $workBase ('_BlipTemp_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        New-Item -ItemType Directory -Force -Path $work | Out-Null

        # 1. Archiv finden, prüfen, entpacken
        Write-Log "1. Prüfe '$($m.archiv)'..."
        $bundled = $null
        $z = [IO.Compression.ZipFile]::OpenRead($pkgPath)
        try {
            if ($m._imPaket) {
                $archPath = Join-Path $work ([IO.Path]::GetFileName([string]$m.archiv))
                [IO.Compression.ZipFileExtensions]::ExtractToFile($z.GetEntry([string]$m.archiv), $archPath, $true)
            }
            if ($m.entpacker) {
                $te = $z.GetEntry([string]$m.entpacker)
                if ($te) { $bundled = Join-Path $work 'UnRAR.exe'; [IO.Compression.ZipFileExtensions]::ExtractToFile($te, $bundled, $true) }
            }
        } finally { $z.Dispose() }
        if (-not $m._imPaket) {
            $fa = Find-Archive $pkgPath $m
            if (-not $fa.Ready) { throw "Das Archiv ist noch nicht vollständig da ($($fa.Status))." }
            $archPath = $fa.Path
        }
        $archSize = (Get-Item -LiteralPath $archPath).Length
        if ($m.sha256) {
            $h = Get-HashWithProgress $archPath
            if ($h -ne $m.sha256) { throw 'Prüfsumme stimmt nicht - Archiv ist beschädigt oder unvollständig.' }
            Write-Log '  Prüfsumme OK'
        }
        # Speicherplatz grob prüfen (entpackt ist meist etwas größer als das Archiv)
        $drive = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($work))
        $need = [long]($archSize * 1.2)
        if ($drive.AvailableFreeSpace -lt $need) {
            $msg = "Auf Laufwerk $($drive.Name) sind nur $(Format-Size $drive.AvailableFreeSpace) frei, benötigt werden ca. $(Format-Size $need)."
            if (-not $interactive) { throw $msg }
            $a = [System.Windows.Forms.MessageBox]::Show("$msg`n`nTrotzdem versuchen?", 'Speicherplatz', 'YesNo', 'Warning')
            if ($a -ne 'Yes') { throw 'Abgebrochen: zu wenig Speicherplatz.' }
        }
        Write-Log "  Entpacke $(Format-Size $archSize) (kann bei großen Dateien einige Minuten dauern)..."
        $content = Join-Path $work 'inhalt'
        if (-not (Expand-BlipArchive $archPath $content ([string]$m.passwort) $bundled)) {
            throw 'Archiv konnte nicht entpackt werden (Passwort falsch, Festplatte voll oder kein passender Entpacker).'
        }
        Write-Log "  Entpackt in $(([DateTime]::Now - $started).ToString('mm\:ss')) min"

        $rules = @($m.verschieben | Where-Object { $_ })
        $ruleRoot = $content

        if ($portable) {
            # 2. Regel-Dateien beiseitelegen, Rest als Programm in den Games-Ordner verschieben
            $stage = Join-Path $work 'regeln'
            foreach ($r in $rules) {
                $s = Get-RuleSource $r
                if (-not $s.Src) { continue }
                $from = Join-Path $content $s.Src; $to = Join-Path $stage $s.Src
                if ((Test-Path -LiteralPath $from) -and -not (Test-Path -LiteralPath $to)) {
                    New-Item -ItemType Directory -Force -Path (Split-Path $to) | Out-Null
                    Move-Item -LiteralPath $from -Destination $to
                    # leer gewordene Elternordner entfernen
                    $par = Split-Path $from
                    while ($par.Length -gt $content.Length -and -not (Get-ChildItem -LiteralPath $par -Force)) {
                        Remove-Item -LiteralPath $par -Force; $par = Split-Path $par
                    }
                }
            }
            if ($rules.Count -gt 0) { $ruleRoot = $stage }
            # Hat das Archiv genau einen Hauptordner, dessen Inhalt nehmen (sonst Games\Spiel\Spiel)
            $mainRoot = $content
            $top = @(Get-ChildItem -LiteralPath $content -Force)
            if ($top.Count -eq 1 -and $top[0].PSIsContainer) { $mainRoot = $top[0].FullName }
            Write-Log "2. Lege Programm nach $instDir..."
            if (-not (Test-Path -LiteralPath $instDir) -and [IO.Path]::GetPathRoot($mainRoot) -eq [IO.Path]::GetPathRoot($instDir)) {
                Move-Item -LiteralPath $mainRoot -Destination $instDir      # sofort, egal wie groß
            } else {
                New-Item -ItemType Directory -Force -Path $instDir | Out-Null
                foreach ($c in @(Get-ChildItem -LiteralPath $mainRoot -Force)) { Move-Merge $c.FullName $instDir $false }
            }
        } elseif ($m.installer) {
            # 2. Installer still ausführen
            $setup = Join-Path $content (([string]$m.installer) -replace '/', '\')
            if (-not (Test-Path -LiteralPath $setup)) { throw "Installer nicht gefunden: $($m.installer)" }
            $argLine = [string]$m.parameter
            if (($m.ordnerUebergeben -or $forceDir) -and $instDir) {
                switch ($m.installerTyp) {
                    'inno' { $argLine += " /DIR=`"$instDir`"" }
                    'nsis' { $argLine += " /D=$instDir" }          # muss am Ende stehen, ohne Anführungszeichen
                    'msi'  { $argLine += " INSTALLDIR=`"$instDir`"" }
                }
            }
            Write-Log "2. Installiere '$($m.installer)'..."
            $before = @(Get-UninstallKeys)
            if ($setup.ToLower().EndsWith('.msi')) { $rc = Invoke-Wait 'msiexec.exe' "/i `"$setup`" $argLine" $false 'Installiere...' }
            else { $rc = Invoke-Wait $setup $argLine $false 'Installiere...' }
            Write-Log "  Installer beendet (Code $rc)"
            if ($rc -ne 0 -and $rc -ne 3010) {
                if (-not $interactive) { throw "Installer meldet Fehlercode $rc" }
                $a = [System.Windows.Forms.MessageBox]::Show("Der Installer hat Code $rc gemeldet. Trotzdem weitermachen?", 'Installer', 'YesNo', 'Warning')
                if ($a -ne 'Yes') { throw "Abgebrochen (Installer-Code $rc)" }
            }
            if (-not $instDir) {
                $instDir = Find-NewInstallDir $before
                if ($instDir) { Write-Log "  Installationsordner erkannt: $instDir" }
            }
        }

        if (-not $instDir -or -not (Test-Path -LiteralPath $instDir)) {
            if ($interactive) {
                $d = New-Object System.Windows.Forms.FolderBrowserDialog
                $d.Description = "Installationsordner von '$($m.name)' konnte nicht erkannt werden. Bitte auswählen:"
                if ($d.ShowDialog() -ne 'OK') { throw 'Kein Installationsordner gewählt.' }
                $instDir = $d.SelectedPath
            } else { throw 'Installationsordner unbekannt.' }
        }

        # 3. Dateien verschieben (gleiche Quelle mehrfach -> bis zur letzten Regel kopieren)
        if ($rules.Count -gt 0) {
            Write-Log '3. Verschiebe Dateien...'
            for ($i = 0; $i -lt $rules.Count; $i++) {
                $src = (Get-RuleSource $rules[$i]).Src
                $usedLater = @($rules[($i + 1)..($rules.Count)] | Where-Object { $_ -and (Get-RuleSource $_).Src -eq $src }).Count -gt 0
                if ($i -eq $rules.Count - 1) { $usedLater = $false }
                Invoke-MoveRule $rules[$i] $ruleRoot $instDir $usedLater
            }
        }

        # 4. Desktop-Verknüpfung
        if ($m.verknuepfung -and $m.verknuepfung.exe) {
            Write-Log '4. Lege Desktop-Verknüpfung an...'
            $rel = ([string]$m.verknuepfung.exe -replace '/', '\').Trim('\')
            $cands = @((Join-Path $instDir $rel))
            if ($rel.Contains('\')) { $cands += (Join-Path $instDir ($rel.Substring($rel.IndexOf('\') + 1))) }   # ohne Hauptordner
            $exe = $cands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
            if (-not $exe) {
                $f = Get-ChildItem -LiteralPath $instDir -Recurse -Filter (Split-Path $rel -Leaf) -ErrorAction SilentlyContinue | Select-Object -First 1
                if ($f) { $exe = $f.FullName }
            }
            if ($exe) {
                $vn = [string]$m.verknuepfung.name; if (-not $vn) { $vn = [IO.Path]::GetFileNameWithoutExtension($exe) }
                $vn = $vn -replace '[\\/:*?"<>|]', '_'
                $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) "$vn.lnk"
                $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
                $sc.TargetPath = $exe; $sc.WorkingDirectory = Split-Path $exe; $sc.IconLocation = "$exe,0"; $sc.Save()
                Write-Log "  OK  $lnk"
            } else { Write-Log "  ! Exe nicht gefunden: $($m.verknuepfung.exe)" }
        }

        Write-Log "FERTIG: '$($m.name)' liegt in $instDir  (Dauer $(([DateTime]::Now - $started).ToString('mm\:ss')) min)"
        $script:lastArchive = $archPath
        return $true
    } catch {
        Write-Log "FEHLER: $($_.Exception.Message)"
        return $false
    } finally {
        Set-Progress -1 'Räume auf...'
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
        Set-Progress $null
    }
}

# Testmodus (ohne Fenster)
if ($TestPaket) {
    $m = Read-Manifest $TestPaket
    if (-not $m) { Write-Host 'Kein gültiges Blip-Paket.'; exit 2 }
    Write-Host (Get-PlanText $m $TestZiel); Write-Host ''
    if (Install-BlipPackage $TestPaket $m $false $TestZiel) { exit 0 } else { exit 1 }
}

# ---------------------------------------------------------------- Fenster
$form = New-Object System.Windows.Forms.Form
$form.Text = 'HMO Empfänger'
$form.Size = New-Object System.Drawing.Size(1020, 820)
$form.MinimumSize = New-Object System.Drawing.Size(900, 680)
$form.StartPosition = 'CenterScreen'
Set-DarkWindow $form

# Breite, mit der die Inhalte angelegt werden (rechts verankerte Elemente wandern beim Vergrößern mit)
$innerW = 950

# --- Karte "Ordner"
$top = New-Object System.Windows.Forms.GroupBox
$top.Text = 'Ordner'; $top.Dock = 'Top'; $top.Height = 126
function New-FolderRow($y, $label, $value) {
    $l = New-Object System.Windows.Forms.Label
    $l.Text = $label; $l.AutoSize = $true; $l.Location = New-Object System.Drawing.Point(14, ($y + 4))
    $tv = New-Object System.Windows.Forms.TextBox
    $tv.Location = New-Object System.Drawing.Point(130, $y); $tv.Width = $innerW - 130 - 230
    $tv.ReadOnly = $true; $tv.Text = $value
    $b = New-Object System.Windows.Forms.Button
    $b.Text = 'Ändern...'; $b.Size = New-Object System.Drawing.Size(100, 30)
    $b.Location = New-Object System.Drawing.Point(($innerW - 210), ($y - 3))
    $top.Controls.AddRange(@($l, $tv, $b))
    $script:rowLabels += ,@($l, $tv)
    @($tv, $b)
}
$script:rowLabels = @()
$txtFolder, $btnFolder = New-FolderRow 38 'Blip-Ordner:' $cfg.Ordner
$txtGames, $btnGames   = New-FolderRow 74 'Games-Ordner:' $cfg.Games
$btnRefresh = New-Object System.Windows.Forms.Button
$btnRefresh.Text = 'Aktualisieren'; $btnRefresh.Size = New-Object System.Drawing.Size(110, 30)
$btnRefresh.Location = New-Object System.Drawing.Point(($innerW - 102), 35)
$top.Controls.Add($btnRefresh)

$gap = New-Object System.Windows.Forms.Panel; $gap.Dock = 'Top'; $gap.Height = 14

# --- Karte "Pakete" (oben) und "Details" (unten)
$split = New-Object System.Windows.Forms.SplitContainer
$split.Dock = 'Fill'; $split.Orientation = 'Horizontal'; $split.SplitterWidth = 14

$grpList = New-Object System.Windows.Forms.GroupBox
$grpList.Text = 'Empfangene Pakete'; $grpList.Dock = 'Fill'
$list = New-Object System.Windows.Forms.ListView
$list.Dock = 'Fill'; $list.View = 'Details'; $list.FullRowSelect = $true
$list.MultiSelect = $false; $list.HideSelection = $false
foreach ($c in @(@('Programm', 260), @('Art', 85), @('Größe', 85), @('Von', 110), @('Erstellt', 135), @('Status', 200))) { [void]$list.Columns.Add($c[0], $c[1]) }
$grpList.Controls.Add($list)
$split.Panel1.Controls.Add($grpList)

$grpDet = New-Object System.Windows.Forms.GroupBox
$grpDet.Text = 'Details'; $grpDet.Dock = 'Fill'
$split.Panel2.Controls.Add($grpDet)

$btnPanel = New-Object System.Windows.Forms.Panel
$btnPanel.Width = $innerW; $btnPanel.Height = 128; $btnPanel.Dock = 'Bottom'

$lblTarget = New-Object System.Windows.Forms.Label
$lblTarget.Text = 'Installieren nach:'; $lblTarget.AutoSize = $true; $lblTarget.Location = New-Object System.Drawing.Point(0, 18)
$txtTarget = New-Object System.Windows.Forms.TextBox
$txtTarget.Location = New-Object System.Drawing.Point(130, 14); $txtTarget.Width = $innerW - 130 - 230
$txtTarget.ReadOnly = $true
$btnTarget = New-Object System.Windows.Forms.Button
$btnTarget.Text = 'Ändern...'; $btnTarget.Size = New-Object System.Drawing.Size(100, 30)
$btnTarget.Location = New-Object System.Drawing.Point(($innerW - 210), 11); $btnTarget.Enabled = $false
$btnTargetReset = New-Object System.Windows.Forms.Button
$btnTargetReset.Text = 'Standard'; $btnTargetReset.Size = New-Object System.Drawing.Size(100, 30)
$btnTargetReset.Location = New-Object System.Drawing.Point(($innerW - 102), 11); $btnTargetReset.Enabled = $false

$btnInstall = New-Object System.Windows.Forms.Button
$btnInstall.Text = 'Installieren'; $btnInstall.Size = New-Object System.Drawing.Size(160, 40)
$btnInstall.Location = New-Object System.Drawing.Point(0, 54); $btnInstall.Enabled = $false
$btnTrash = New-Object System.Windows.Forms.Button
$btnTrash.Text = 'Paket löschen'; $btnTrash.Size = New-Object System.Drawing.Size(130, 40)
$btnTrash.Location = New-Object System.Drawing.Point(168, 54); $btnTrash.Enabled = $false

# Eigener schlanker Fortschrittsbalken
$prog = New-Object System.Windows.Forms.Panel
$prog.Location = New-Object System.Drawing.Point(316, 70); $prog.Size = New-Object System.Drawing.Size(300, 8)
$prog.BackColor = $T.Raised; $prog.Visible = $false
$progFill = New-Object System.Windows.Forms.Panel
$progFill.BackColor = $T.Accent; $progFill.Height = 8; $progFill.Width = 0
$prog.Controls.Add($progFill)
$progLabel = New-Object System.Windows.Forms.Label
$progLabel.AutoSize = $true; $progLabel.Location = New-Object System.Drawing.Point(626, 64); $progLabel.ForeColor = $T.Muted

$chkDelete = New-Object System.Windows.Forms.CheckBox
$chkDelete.Text = 'Nach erfolgreicher Installation Paket und Archiv endgültig löschen (spart Platz)'
$chkDelete.AutoSize = $true; $chkDelete.Location = New-Object System.Drawing.Point(0, 104); $chkDelete.Checked = $cfg.Loeschen

$btnPanel.Controls.AddRange(@($lblTarget, $txtTarget, $btnTarget, $btnTargetReset, $btnInstall, $btnTrash, $prog, $progLabel, $chkDelete))
$script:prog = $prog; $script:progFill = $progFill; $script:progLabel = $progLabel; $script:marq = 0

$txtLog = New-Object System.Windows.Forms.RichTextBox
$txtLog.Dock = 'Fill'; $txtLog.Multiline = $true; $txtLog.ReadOnly = $true; $txtLog.ScrollBars = 'Vertical'; $txtLog.DetectUrls = $false
$txtLog.ForeColor = $T.Text
$txtLog.Font = New-Object System.Drawing.Font('Cascadia Mono', 9.5)
if ($txtLog.Font.Name -ne 'Cascadia Mono') { $txtLog.Font = New-Object System.Drawing.Font('Consolas', 10) }
$grpDet.Controls.Add($txtLog); $grpDet.Controls.Add($btnPanel); $txtLog.BringToFront()

# Rechte Buttons und Feldbreiten an die Fenstergröße anpassen
function Update-RightLayout {
    $w = $top.ClientSize.Width - 14
    $btnRefresh.Left = $w - $btnRefresh.Width
    $btnFolder.Left = $btnRefresh.Left - 8 - $btnFolder.Width; $btnGames.Left = $btnFolder.Left
    $txtFolder.Width = [math]::Max(100, $btnFolder.Left - 10 - $txtFolder.Left); $txtGames.Width = $txtFolder.Width
    $w2 = $btnPanel.ClientSize.Width
    $btnTargetReset.Left = $w2 - $btnTargetReset.Width
    $btnTarget.Left = $btnTargetReset.Left - 8 - $btnTarget.Width
    $txtTarget.Width = [math]::Max(100, $btnTarget.Left - 10 - $txtTarget.Left)
    foreach ($pair in $script:rowLabels) { $pair[0].Left = 14; $pair[0].Top = $pair[1].Top + [int](($pair[1].Height - $pair[0].Height) / 2) }
    $lblTarget.Top = $txtTarget.Top + [int](($txtTarget.Height - $lblTarget.Height) / 2)
}
$top.Add_Resize({ Update-RightLayout }); $btnPanel.Add_Resize({ Update-RightLayout })

# --- Kopfzeile mit Admin-Hinweis
$header = New-Header 'HMO Empfänger' 'Pakete von deinen Freunden automatisch installieren'
$lblAdmin = New-Object System.Windows.Forms.Label
$lblAdmin.AutoSize = $true; $lblAdmin.Anchor = 'Top, Right'; $lblAdmin.BackColor = $T.Raised
$lblAdmin.Padding = New-Object System.Windows.Forms.Padding(10, 6, 10, 6); $lblAdmin.Font = $fontSemi
$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if ($isAdmin) { $lblAdmin.Text = '●  Administrator'; $lblAdmin.ForeColor = $T.Good }
else { $lblAdmin.Text = '●  Ohne Adminrechte'; $lblAdmin.ForeColor = $T.Bad }
$header.Controls.Add($lblAdmin)

$body = New-Object System.Windows.Forms.Panel
$body.Dock = 'Fill'; $body.Padding = New-Object System.Windows.Forms.Padding(18, 14, 18, 16)
$body.Controls.Add($split); $body.Controls.Add($gap); $body.Controls.Add($top); $split.BringToFront()
$form.Controls.Add($body); $form.Controls.Add($header); $body.BringToFront()

# ---------------------------------------------------------------- Logik
$script:lastSnap = ''
$script:busy = $false

function Get-PkgKey($f) { "$($f.Name)|$($f.Length)" }
function Get-Selected { if ($list.SelectedItems.Count -eq 0) { return $null }; $list.SelectedItems[0].Tag }

function Update-List([bool]$announce) {
    $folder = $txtFolder.Text
    if (-not (Test-Path $folder)) { return }
    $all = @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue)
    $pkgs = @($all | Where-Object { $_.Name -like '*.blip.zip' } | Sort-Object LastWriteTime -Descending)
    $snap = ($all | Where-Object { $_.Extension -match '^\.(zip|rar|7z)$' } | ForEach-Object { "$($_.Name)|$($_.Length)|$($_.LastWriteTime.Ticks)" }) -join ';'
    if ($snap -eq $script:lastSnap) { return }
    $script:lastSnap = $snap

    $old = @($list.Items | ForEach-Object { $_.Tag.Path })
    $sel = Get-Selected; $selPath = $null; if ($sel) { $selPath = $sel.Path }
    $list.BeginUpdate(); $list.Items.Clear()
    $neu = $false
    foreach ($f in $pkgs) {
        $m = Read-Manifest $f.FullName
        if (-not $m) { continue }
        if (Update-OnlineFromManifest $m) { [void](Send-Status $script:stateText); Update-OnlinePill }
        $key = Get-PkgKey $f
        $fa = Find-Archive $f.FullName $m
        $art = 'Setup'; if (Test-Portable $m) { $art = 'Portable' }
        $sz = ''; if ($m.groesse) { $sz = Format-Size $m.groesse }
        $it = New-Object System.Windows.Forms.ListViewItem([string]$m.name)
        foreach ($v in @($art, $sz, [string]$m.von, [string]$m.erstellt)) { [void]$it.SubItems.Add($v) }
        $it.UseItemStyleForSubItems = $false
        if ($installed.ContainsKey($key)) { [void]$it.SubItems.Add('✓  installiert'); foreach ($si in $it.SubItems) { $si.ForeColor = $T.Muted } }
        elseif (-not $fa.Ready) { [void]$it.SubItems.Add("⧗  $($fa.Status)"); $it.SubItems[5].ForeColor = $T.Warn }
        else { [void]$it.SubItems.Add('●  bereit'); $it.SubItems[5].ForeColor = $T.Good; $it.Font = $fontSemi }
        $it.SubItems[1].ForeColor = $T.Muted; if (-not $installed.ContainsKey($key)) { $it.SubItems[1].ForeColor = $T.Accent }
        $it.Tag = @{ Path = $f.FullName; Key = $key; M = $m; Ready = $fa.Ready; Archive = $fa.Path }
        if ($old -notcontains $f.FullName) { $neu = $true }
        if ($f.FullName -eq $selPath) { $it.Selected = $true }
        [void]$list.Items.Add($it)
    }
    $list.EndUpdate()
    if ($announce -and $neu) {
        $form.Activate(); [System.Media.SystemSounds]::Asterisk.Play()
        if ($list.SelectedItems.Count -eq 0 -and $list.Items.Count -gt 0) { $list.Items[0].Selected = $true }
    }
    Show-Selected
}

$script:overrides = @{}        # eigener Zielordner pro Paket
$script:settingTarget = $false

function Get-Override($s) { if ($s -and $script:overrides.ContainsKey($s.Key)) { return $script:overrides[$s.Key] }; '' }

function Update-TargetBox($s) {
    $script:settingTarget = $true
    if (-not $s) {
        $txtTarget.Text = ''; $txtTarget.ReadOnly = $true; $btnTarget.Enabled = $false; $btnTargetReset.Enabled = $false
    } else {
        $can = Test-CanChangeDir $s.M
        $d = Get-TargetDir $s.M (Get-Override $s)
        if (-not $d) { $d = '(wird nach der Installation erkannt)' }
        if (-not $can) { $d += '   - bei diesem Installer nicht änderbar' }
        if ($txtTarget.Text -ne $d) { $txtTarget.Text = $d }
        $txtTarget.ReadOnly = -not $can; $btnTarget.Enabled = $can
        if ($can) { $txtTarget.ForeColor = $T.Text } else { $txtTarget.ForeColor = $T.Muted }
        $btnTargetReset.Enabled = $can -and [bool](Get-Override $s)
    }
    $script:settingTarget = $false
}

function Show-Selected {
    if ($script:busy) { return }
    $s = Get-Selected
    $btnInstall.Enabled = [bool]($s -and $s.Ready); $btnTrash.Enabled = [bool]$s
    Update-TargetBox $s
    if (-not $s) {
        if ($list.Items.Count -gt 0) { $txtLog.Text = 'Wähle oben ein Paket aus.' } else { $txtLog.Text = 'Warte auf Pakete von Blip... (Dateien mit der Endung .blip.zip)' }
        return
    }
    $tv = (Get-PlanText $s.M (Get-Override $s)) + "`r`n`r`n"
    if ($s.Ready) { $tv += 'Klicke auf "Installieren", um alles automatisch auszuführen.' }
    else { $tv += "Noch nicht bereit: $((Find-Archive $s.Path $s.M).Status). Das Archiv muss ebenfalls per Blip ankommen." }
    if ($txtLog.Text -ne $tv) { $txtLog.Text = $tv }
}

$list.Add_SelectedIndexChanged({ Show-Selected })

# Zielordner von Hand eintippen
$txtTarget.Add_TextChanged({
    if ($script:settingTarget) { return }
    $s = Get-Selected; if (-not $s) { return }
    $v = $txtTarget.Text.Trim()
    if ($v -and [IO.Path]::IsPathRooted($v) -and $v -ne (Resolve-Placeholders ([string]$s.M.installOrdner))) { $script:overrides[$s.Key] = $v }
    else { [void]$script:overrides.Remove($s.Key) }
    $btnTargetReset.Enabled = [bool](Get-Override $s)
    $txtLog.Text = (Get-PlanText $s.M (Get-Override $s))
})

# Ordner auswählen: Programmordner wird darin angelegt (z.B. E:\Spiele -> E:\Spiele\MeinSpiel)
$btnTarget.Add_Click({
    $s = Get-Selected; if (-not $s) { return }
    $def = Get-TargetDir $s.M ''
    $leaf = ''; if ($def) { $leaf = Split-Path $def -Leaf }
    if (-not $leaf) { $leaf = ([string]$s.M.name) -replace '[\\/:*?"<>|]', '_' }
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = "Wo soll '$($s.M.name)' hin? Der Ordner '$leaf' wird darin angelegt."
    $cur = Get-TargetDir $s.M (Get-Override $s); if ($cur) { $d.SelectedPath = Split-Path $cur }
    if ($d.ShowDialog() -ne 'OK') { return }
    $sel = $d.SelectedPath.TrimEnd('\')
    if ((Split-Path $sel -Leaf) -ieq $leaf) { $new = $sel } else { $new = Join-Path $sel $leaf }
    $script:overrides[$s.Key] = $new
    Show-Selected
})
$btnTargetReset.Add_Click({ $s = Get-Selected; if ($s) { [void]$script:overrides.Remove($s.Key); Show-Selected } })

$btnInstall.Add_Click({
    $s = Get-Selected; if (-not $s -or -not $s.Ready) { return }
    $ov = Get-Override $s
    $ans = [System.Windows.Forms.MessageBox]::Show("Paket '$($s.M.name)' von $($s.M.von) jetzt installieren?`n`n" + (Get-PlanText $s.M $ov), 'Installieren', 'YesNo', 'Question')
    if ($ans -ne 'Yes') { return }
    $script:busy = $true; $timer.Stop()
    $btnInstall.Enabled = $false; $btnTrash.Enabled = $false; $btnFolder.Enabled = $false; $btnGames.Enabled = $false; $btnRefresh.Enabled = $false
    $txtTarget.ReadOnly = $true; $btnTarget.Enabled = $false; $btnTargetReset.Enabled = $false
    $txtLog.Clear(); $script:logBox = $txtLog
    $script:stateText = "installiert $($s.M.name)"; [void](Send-Status $script:stateText)
    $ok = Install-BlipPackage $s.Path $s.M $true $ov
    $script:stateText = 'bereit'
    $btnFolder.Enabled = $true; $btnGames.Enabled = $true; $btnRefresh.Enabled = $true; $script:busy = $false
    if ($ok) {
        $installed[$s.Key] = $true; Save-Done; Add-Program ([string]$s.M.name); [void](Send-Status $script:stateText)
        if ($chkDelete.Checked) {
            Remove-Item -LiteralPath $s.Path -Force -ErrorAction SilentlyContinue
            if (-not $s.M._imPaket -and $script:lastArchive) { Remove-Item -LiteralPath $script:lastArchive -Force -ErrorAction SilentlyContinue }
            Write-Log 'Paket und Archiv gelöscht.'
        }
        [void][System.Windows.Forms.MessageBox]::Show("'$($s.M.name)' ist fertig.", 'Fertig', 'OK', 'Information')
    } else {
        [void][System.Windows.Forms.MessageBox]::Show('Das hat nicht geklappt. Details stehen im Protokoll.', 'Fehler', 'OK', 'Error')
    }
    $script:logBox = $null
    $keepLog = $txtLog.Text
    $script:lastSnap = ''; Update-List $false
    $txtLog.Text = $keepLog
    $timer.Start()
})

$btnTrash.Add_Click({
    $s = Get-Selected; if (-not $s) { return }
    $files = @($s.Path); if ($s.Archive) { $files += $s.Archive }
    $ans = [System.Windows.Forms.MessageBox]::Show("Diese Dateien endgültig löschen?`n`n" + (($files | ForEach-Object { [IO.Path]::GetFileName($_) }) -join "`n"), 'Löschen', 'YesNo', 'Question')
    if ($ans -ne 'Yes') { return }
    foreach ($f in $files) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    $script:lastSnap = ''; Update-List $false
})

$btnRefresh.Add_Click({ $script:lastSnap = ''; Update-List $false })
$btnFolder.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = 'Ordner, in den Blip empfangene Dateien speichert'
    $d.SelectedPath = $txtFolder.Text
    if ($d.ShowDialog() -eq 'OK') {
        $txtFolder.Text = $d.SelectedPath; $cfg.Ordner = $d.SelectedPath; Save-Config
        $script:lastSnap = ''; Update-List $false
    }
})
$btnGames.Add_Click({
    $d = New-Object System.Windows.Forms.FolderBrowserDialog
    $d.Description = 'Ordner für portable Spiele/Programme (z.B. D:\Games)'
    $d.SelectedPath = $txtGames.Text
    if ($d.ShowDialog() -eq 'OK') { $txtGames.Text = $d.SelectedPath; $cfg.Games = $d.SelectedPath; Save-Config; Show-Selected }
})
$chkDelete.Add_CheckedChanged({ $cfg.Loeschen = $chkDelete.Checked; Save-Config })

$timer = New-Object System.Windows.Forms.Timer
$timer.Interval = 3000
$timer.Add_Tick({ if (-not $script:busy) { Update-List $true } })

# --- Online-Status alle 30 Sekunden senden
$hbTimer = New-Object System.Windows.Forms.Timer
$hbTimer.Interval = 30000
$hbTimer.Add_Tick({ $script:onlineOk = Send-Status $script:stateText; Update-OnlinePill })

# --- Automatische Updates (beim Start und alle 30 Minuten, nie während einer Installation)
function Invoke-UpdateCheck {
    if ($script:busy) { return }
    $info = Get-UpdateInfo
    if (-not $info) { return }
    $lblVer.Text = "  Update auf v$($info.version)...  "; $lblVer.ForeColor = $T.Warn; Set-AdminPill; [System.Windows.Forms.Application]::DoEvents()
    try {
        Install-AppUpdate $info @('BlipEmpfaenger.ps1', 'logo.png')
        [void](Send-Status 'offline')
        Restart-App
    } catch {
        $lblVer.Text = "v$AppVersion"; $lblVer.ForeColor = $T.Muted; Set-AdminPill
    }
}
$updTimer = New-Object System.Windows.Forms.Timer
$updTimer.Interval = 30 * 60 * 1000
$updTimer.Add_Tick({ Invoke-UpdateCheck })

$form.Add_Shown({
    $split.SplitterDistance = [int]($split.Height * 0.42); Set-LastColumnFill $list; Set-AdminPill; Update-RightLayout
    Update-List $false; Show-Selected; $timer.Start()
    $script:onlineOk = Send-Status $script:stateText; Update-OnlinePill; $hbTimer.Start()
    Invoke-UpdateCheck; $updTimer.Start()
})
$form.Add_FormClosing({ $timer.Stop(); $hbTimer.Stop(); $updTimer.Stop(); [void](Send-Status 'offline') })

# --- Etiketten oben rechts: Online, Version, Admin
$lblOnline = New-Pill '' $T.Muted
$lblVer = New-Pill "v$AppVersion" $T.Muted
$header.Controls.AddRange(@($lblOnline, $lblVer))
function Update-OnlinePill {
    if (-not $cfg.OnlineKey) { $lblOnline.Text = '○  Offline-Modus'; $lblOnline.ForeColor = $T.Muted }
    elseif ($script:onlineOk) { $lblOnline.Text = "●  Online als $($cfg.Name)"; $lblOnline.ForeColor = $T.Good }
    else { $lblOnline.Text = '●  Keine Verbindung'; $lblOnline.ForeColor = $T.Warn }
    Set-AdminPill
}
function Set-AdminPill {
    $x = $header.ClientSize.Width - 22
    foreach ($l in @($lblAdmin, $lblVer, $lblOnline)) { $x -= $l.Width; $l.Location = New-Object System.Drawing.Point($x, 26); $x -= 8 }
}
$header.Add_Resize({ Set-AdminPill })
Update-OnlinePill

# Design anwenden
Format-Button $btnInstall 'primary' $Ico.Install; Format-Button $btnTrash 'danger' $Ico.Delete
Format-Button $btnFolder 'normal' $Ico.Folder; Format-Button $btnGames 'normal' $Ico.Folder; Format-Button $btnRefresh 'normal' $Ico.Refresh
Format-Button $btnTarget 'normal' $Ico.Folder; Format-Button $btnTargetReset 'normal' $Ico.Reset
Set-Theme $form
$txtLog.BackColor = $T.Bg; $txtLog.BorderStyle = 'None'
[void]$form.ShowDialog()
