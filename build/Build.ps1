# Baut dist\BlipEmpfaenger-Setup.exe und dist\BlipAdmin-Setup.exe
# Aufruf: powershell -ExecutionPolicy Bypass -File build\Build.ps1 [-UpdateUrl https://raw.githubusercontent.com/<name>/<repo>/main/]
param([string]$UpdateUrl = '')
$ErrorActionPreference = 'Stop'
$root  = Split-Path $PSScriptRoot -Parent
$build = $PSScriptRoot
$dist  = Join-Path $root 'dist'
$stage = Join-Path $dist 'stage'
$csc   = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
Add-Type -AssemblyName System.Drawing, System.IO.Compression.FileSystem

if (-not $UpdateUrl) {
    # aus der Git-Remote ableiten (https://github.com/<name>/<repo>(.git))
    try {
        $remote = (& git -C $root remote get-url origin 2>$null)
        if ($remote -match 'github\.com[/:]([^/]+)/([^/.]+)') { $UpdateUrl = "https://raw.githubusercontent.com/$($Matches[1])/$($Matches[2])/main/" }
    } catch { }
}
Write-Host "Update-Adresse: $(if ($UpdateUrl) { $UpdateUrl } else { '(keine)' })"

# ---------------------------------------------------------------- Icon
$ico = Join-Path $build 'blip.ico'
if (-not (Test-Path $ico)) {
    $sizes = 16, 24, 32, 48, 64, 128, 256
    $pngs = foreach ($s in $sizes) {
        $bmp = New-Object System.Drawing.Bitmap $s, $s
        $g = [System.Drawing.Graphics]::FromImage($bmp)
        $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAliasGridFit'
        $r = New-Object System.Drawing.Rectangle 0, 0, ($s - 1), ($s - 1)
        $rad = [int]($s * 0.26); $d = $rad * 2
        $p = New-Object System.Drawing.Drawing2D.GraphicsPath
        $p.AddArc(0, 0, $d, $d, 180, 90); $p.AddArc($r.Right - $d, 0, $d, $d, 270, 90)
        $p.AddArc($r.Right - $d, $r.Bottom - $d, $d, $d, 0, 90); $p.AddArc(0, $r.Bottom - $d, $d, $d, 90, 90); $p.CloseFigure()
        $br = New-Object System.Drawing.Drawing2D.LinearGradientBrush($r, [System.Drawing.Color]::FromArgb(92, 124, 250), [System.Drawing.Color]::FromArgb(168, 85, 247), 45)
        $g.FillPath($br, $p)
        $f = New-Object System.Drawing.Font('Segoe UI Black', [single]($s * 0.52), [System.Drawing.FontStyle]::Regular, [System.Drawing.GraphicsUnit]::Pixel)
        $sf = New-Object System.Drawing.StringFormat; $sf.Alignment = 'Center'; $sf.LineAlignment = 'Center'
        $g.DrawString('B', $f, [System.Drawing.Brushes]::White, (New-Object System.Drawing.RectangleF 0, ($s * 0.02), $s, $s), $sf)
        $g.Dispose()
        $ms = New-Object IO.MemoryStream; $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $bmp.Dispose()
        , $ms.ToArray()
    }
    $out = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $out
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$sizes.Count)
    $offset = 6 + 16 * $sizes.Count
    for ($i = 0; $i -lt $sizes.Count; $i++) {
        $s = $sizes[$i]; $b = if ($s -ge 256) { 0 } else { $s }
        $w.Write([byte]$b); $w.Write([byte]$b); $w.Write([byte]0); $w.Write([byte]0)
        $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$pngs[$i].Length); $w.Write([uint32]$offset)
        $offset += $pngs[$i].Length
    }
    foreach ($png in $pngs) { $w.Write($png) }
    $w.Flush(); [IO.File]::WriteAllBytes($ico, $out.ToArray())
    Write-Host 'Icon erstellt'
}

# ---------------------------------------------------------------- Manifeste
$manAdmin = Join-Path $build 'admin.manifest'
$manUser  = Join-Path $build 'user.manifest'
$manTpl = '<?xml version="1.0" encoding="utf-8" standalone="yes"?>' + "`r`n" +
  '<assembly xmlns="urn:schemas-microsoft-com:asm.v1" manifestVersion="1.0">' + "`r`n" +
  '  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v3"><security><requestedPrivileges>' + "`r`n" +
  '    <requestedExecutionLevel level="@@LVL@@" uiAccess="false"/>' + "`r`n" +
  '  </requestedPrivileges></security></trustInfo>' + "`r`n" +
  '</assembly>' + "`r`n"
[IO.File]::WriteAllText($manAdmin, $manTpl.Replace('@@LVL@@', 'requireAdministrator'), [Text.Encoding]::ASCII)
[IO.File]::WriteAllText($manUser,  $manTpl.Replace('@@LVL@@', 'asInvoker'), [Text.Encoding]::ASCII)

function Invoke-Csc([string[]]$cscArgs) {
    $o = & $csc /nologo /optimize+ /platform:anycpu @cscArgs 2>&1
    if ($LASTEXITCODE -ne 0) { $o | Write-Host; throw 'Kompilieren fehlgeschlagen' }
}

# ---------------------------------------------------------------- Bauen
Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue
$version = (Get-Content (Join-Path $root 'app\version.txt') -Raw).Trim()
$sma = (Get-ChildItem "$env:WINDIR\Microsoft.NET\assembly\GAC_MSIL\System.Management.Automation" -Recurse -Filter System.Management.Automation.dll | Select-Object -First 1).FullName
$refs = '/r:System.Windows.Forms.dll', '/r:System.Drawing.dll', '/r:System.IO.Compression.dll', '/r:System.IO.Compression.FileSystem.dll', '/r:System.Management.dll'

foreach ($kind in @(
        @{ Def = 'RECV';  Name = 'BlipEmpfaenger'; Script = 'BlipEmpfaenger.ps1'; Launcher = $manAdmin; Setup = $manAdmin },
        @{ Def = 'ADMIN'; Name = 'BlipAdmin';      Script = 'BlipAdmin.ps1';      Launcher = $manUser;  Setup = $manAdmin })) {
    $s = Join-Path $stage $kind.Name
    New-Item -ItemType Directory -Force (Join-Path $s 'app') | Out-Null
    Write-Host "Baue $($kind.Name)..."
    Invoke-Csc (@('/target:winexe', "/define:$($kind.Def)", "/win32icon:$ico", "/win32manifest:$($kind.Launcher)", "/out:$(Join-Path $s ($kind.Name + '.exe'))") + $refs + (Join-Path $build 'Launcher.cs'))
    Copy-Item (Join-Path $root "app\$($kind.Script)") (Join-Path $s 'app')
    Copy-Item (Join-Path $root 'app\version.txt') (Join-Path $s 'app')
    if (Test-Path (Join-Path $root 'app\logo.png')) { Copy-Item (Join-Path $root 'app\logo.png') (Join-Path $s 'app') }
    # Easter-Egg-Video nur in den Empfänger-Installer (nicht ins öffentliche Repo, nicht in Auto-Updates)
    if ($kind.Def -eq 'RECV' -and (Test-Path (Join-Path $root 'app\easter.mp4'))) { Copy-Item (Join-Path $root 'app\easter.mp4') (Join-Path $s 'app') }
    ConvertTo-Json -InputObject ([ordered]@{ updateUrl = $UpdateUrl }) | Set-Content (Join-Path $s 'app\config.json') -Encoding UTF8
    $zip = Join-Path $stage "$($kind.Name)-payload.zip"
    [IO.Compression.ZipFile]::CreateFromDirectory($s, $zip)
    $out = Join-Path $dist "$($kind.Name)-Setup.exe"
    Invoke-Csc (@('/target:winexe', "/define:$($kind.Def)", "/win32icon:$ico", "/win32manifest:$($kind.Setup)", "/resource:$zip,payload.zip", "/out:$out") + $refs + (Join-Path $build 'Setup.cs'))
    Write-Host "  -> $out ($([int]((Get-Item $out).Length / 1KB)) KB)"
}
Remove-Item $stage -Recurse -Force
Write-Host "Fertig: Version $version"
