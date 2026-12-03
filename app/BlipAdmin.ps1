# HMO Admin (WPF, Liquid Glass) - Installationspakete für Freunde bauen
# Start: über BlipAdmin.exe
param([string]$BlipMode, [string]$BlipArg, [string]$BlipArg2)

# Update anwenden: wartet bis die alte Instanz beendet ist (Dateien entsperrt), kopiert, startet neu.
if ($BlipMode -eq 'applyupdate' -and $BlipArg -and (Test-Path -LiteralPath $BlipArg)) {
    if ($BlipArg2) { try { $op = Get-Process -Id ([int]$BlipArg2) -ErrorAction SilentlyContinue; if ($op) { [void]$op.WaitForExit(20000) } } catch {} }
    Start-Sleep -Milliseconds 400
    foreach ($src in @(Get-ChildItem -LiteralPath $BlipArg -File)) {
        $dst = Join-Path $PSScriptRoot $src.Name
        for ($i = 0; $i -lt 40; $i++) { try { Copy-Item -LiteralPath $src.FullName -Destination $dst -Force -ErrorAction Stop; break } catch { Start-Sleep -Milliseconds 300 } }
    }
    try { Remove-Item -LiteralPath $BlipArg -Recurse -Force -ErrorAction SilentlyContinue } catch {}
    try { $exe = Join-Path (Split-Path $PSScriptRoot) 'BlipAdmin.exe'; if (Test-Path $exe) { Start-Process -FilePath $exe } } catch {}
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms, System.Drawing, System.IO.Compression, System.IO.Compression.FileSystem
if (-not ('Blip.Glass' -as [type])) {
    Add-Type -Namespace Blip -Name Glass -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
[StructLayout(LayoutKind.Sequential)] public struct MARGINS { public int L, R, T, B; }
[DllImport("dwmapi.dll")] public static extern int DwmExtendFrameIntoClientArea(IntPtr h, ref MARGINS m);
[DllImport("shell32.dll", CharSet = CharSet.Unicode)] public static extern int SetCurrentProcessExplicitAppUserModelID(string id);
[DllImport("user32.dll")] public static extern System.IntPtr SendMessage(System.IntPtr h, int msg, System.IntPtr w, System.IntPtr l);
'@
}
# Eigene App-Kennung, damit die Taskleiste das Foto-Icon zeigt statt des PowerShell-Icons
try { [void][Blip.Glass]::SetCurrentProcessExplicitAppUserModelID('HMO.Admin') } catch {}

# ================================================================ Online: Updates
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$AppDir = $PSScriptRoot
$AppVersion = '0.0.0'
try { $AppVersion = (Get-Content (Join-Path $AppDir 'version.txt') -Raw -ErrorAction Stop).Trim() } catch { }
$UpdateUrl = ''
try { $UpdateUrl = [string](Get-Content (Join-Path $AppDir 'config.json') -Raw -ErrorAction Stop | ConvertFrom-Json).updateUrl } catch { }

function Test-NewerVersion([string]$a, [string]$b) { try { return ([version]$a) -gt ([version]$b) } catch { return $false } }
function Get-UpdateInfo {
    if (-not $UpdateUrl) { return $null }
    try {
        $v = Invoke-RestMethod -Uri ($UpdateUrl + 'version.json?t=' + [DateTime]::UtcNow.Ticks) -TimeoutSec 8 -UseBasicParsing
        if ($v.version -and (Test-NewerVersion ([string]$v.version) $AppVersion)) { return $v }
    } catch { }
    $null
}
function Install-AppUpdate($info, [string[]]$files) {
    $tmp = Join-Path $env:TEMP ('BlipUpdate_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    foreach ($f in $files) {
        $want = [string]$info.files.$f
        if (-not $want) { continue }
        $dst = Join-Path $tmp $f
        Invoke-WebRequest -Uri ($UpdateUrl + 'app/' + $f + '?t=' + [DateTime]::UtcNow.Ticks) -OutFile $dst -UseBasicParsing -TimeoutSec 120
        if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -ne $want.ToUpper()) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue; throw "Prüfsumme von $f stimmt nicht" }
    }
    [IO.File]::WriteAllText((Join-Path $tmp 'version.txt'), [string]$info.version)
    $exe = Get-ChildItem -LiteralPath (Split-Path $AppDir) -Filter 'Blip*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*Setup*' -and $_.Name -notlike '*uninstall*' } | Select-Object -First 1
    if ($exe) {
        # Helfer startet, wartet auf unser Ende (Dateien entsperrt), kopiert und startet neu. Bei Bedarf eleviert.
        Start-Process -FilePath $exe.FullName -ArgumentList 'applyupdate', $tmp, $PID -Verb RunAs
        return 'helper'
    }
    foreach ($f in @(Get-ChildItem -LiteralPath $tmp -File)) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $AppDir $f.Name) -Force }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    return 'direct'
}
function Restart-App {
    $exe = Get-ChildItem -LiteralPath (Split-Path $AppDir) -Filter 'Blip*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*Setup*' } | Select-Object -First 1
    if ($exe) { Start-Process -FilePath $exe.FullName -WorkingDirectory $exe.DirectoryName }
    [Environment]::Exit(0)
}
function Get-SafeKey([string]$s) { ($s -replace '[.#$\[\]/]', '_').Trim() }
function Start-QuickAssist { try { Start-Process 'quickassist.exe' -ErrorAction Stop; return $true } catch {}; try { Start-Process 'explorer.exe' 'shell:AppsFolder\MicrosoftCorporationII.QuickAssist_8wekyb3d8bbwe!App' -ErrorAction Stop; return $true } catch {}; try { Start-Process 'ms-quick-assist:' -ErrorAction Stop; return $true } catch {}; $false }
# Admin legt den Schnellhilfe-Code unter codes/<freund> ab; der Empfänger holt ihn
function Send-AdminCode([string]$friend, [string]$code) {
    $o = $script:online; if (-not $o.firebaseUrl -or -not $o.firebaseKey) { return $false }
    $uri = "$($o.firebaseUrl.TrimEnd('/'))/$($o.firebaseKey)/codes/$(Get-SafeKey $friend).json"
    $json = ConvertTo-Json -InputObject ([ordered]@{ code = $code; ts = (Get-Date -Format 's') }) -Compress
    try { Invoke-RestMethod -Method Put -Uri $uri -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 5 | Out-Null; return $true } catch { return $false }
}
$script:notifiedHelp = @{}; $script:firstStatus = $true

function Get-HashWithProgress($path, [scriptblock]$onProgress) {
    $sha = [Security.Cryptography.SHA256]::Create()
    $fs = [IO.File]::OpenRead($path)
    $buf = New-Object byte[] (8MB); $total = [math]::Max([long]1, [long]$fs.Length); $done = 0; $last = [DateTime]::Now
    try {
        while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) {
            [void]$sha.TransformBlock($buf, 0, $n, $null, 0); $done += $n
            if (([DateTime]::Now - $last).TotalMilliseconds -gt 250) { & $onProgress ([int](100 * $done / $total)); [System.Windows.Forms.Application]::DoEvents(); $last = [DateTime]::Now }
        }
        [void]$sha.TransformFinalBlock($buf, 0, 0)
        ([BitConverter]::ToString($sha.Hash) -replace '-', '')
    } finally { $fs.Dispose(); $sha.Dispose() }
}

# ================================================================ Daten
$baseDir     = Join-Path $env:APPDATA 'BlipAdmin'
$projDir     = Join-Path $baseDir 'Projekte'
$friendsFile = Join-Path $baseDir 'freunde.json'
$onlineFile  = Join-Path $baseDir 'online.json'
New-Item -ItemType Directory -Force -Path $projDir | Out-Null

$script:online = [pscustomobject]@{ firebaseUrl = ''; firebaseKey = ''; repoUrl = ''; repoDir = ''; nick = '' }
if (Test-Path $onlineFile) {
    try { $j = Get-Content $onlineFile -Raw | ConvertFrom-Json; foreach ($k in 'firebaseUrl', 'firebaseKey', 'repoUrl', 'repoDir', 'nick') { if ($j.$k) { $script:online.$k = [string]$j.$k } } } catch { }
}
function Save-Online { $script:online | ConvertTo-Json | Set-Content $onlineFile -Encoding UTF8 }
function Get-AdminName { if ($script:online.nick) { $script:online.nick } else { $env:USERNAME } }

$types = [ordered]@{
    'Inno Setup'                               = @('inno', '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP-')
    'NSIS (Nullsoft)'                          = @('nsis', '/S')
    'MSI'                                      = @('msi', '/qn /norestart')
    'InstallShield'                            = @('installshield', '/s /v"/qn"')
    'Eigene Parameter'                         = @('custom', '')
    'Portable (nur entpacken, kein Installer)' = @('portable', '')
}
function Get-TypeName($code) { if ($code -eq 'none') { $code = 'portable' }; foreach ($k in $types.Keys) { if ($types[$k][0] -eq $code) { return $k } }; 'Inno Setup' }
function Test-Portable($code) { @('portable', 'none') -contains $code }
function New-Project {
    @{ name = ''; archiv = ''; passwort = ''; installer = ''; typ = 'inno'; parameter = $types['Inno Setup'][1]
       installOrdner = ''; uebergeben = $true; vExe = ''; vName = ''; hashFuer = ''; hash = ''
       regeln = (New-Object System.Collections.ArrayList) }
}
$script:proj = New-Project
$script:currentFriend = $null
$script:loading = $false
$script:status = @{}

function Get-UnrarPath { @("$env:ProgramFiles\WinRAR\UnRAR.exe", "${env:ProgramFiles(x86)}\WinRAR\UnRAR.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1 }

# Liefert @{ Entries=[string[]]; Installer=[string[]]; Exes=[string[]] } oder $null bei Lesefehler
function Get-ArchiveEntries($p, $pw) {
    if (-not $p -or -not (Test-Path -LiteralPath $p)) { return $null }
    $lines = @()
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
    if ($lines.Count -eq 0) { return $null }
    $set = New-Object 'System.Collections.Generic.SortedSet[string]' -ArgumentList ([StringComparer]::OrdinalIgnoreCase)
    $inst = New-Object System.Collections.ArrayList; $exes = New-Object System.Collections.ArrayList
    foreach ($l in $lines) {
        $e = ($l -replace '\\', '/').Trim().TrimEnd('/'); if (-not $e) { continue }
        $parts = $e -split '/'
        for ($i = 1; $i -lt $parts.Count; $i++) { [void]$set.Add((($parts[0..($i - 1)]) -join '/') + '/') }
        if ($l.TrimEnd().EndsWith('/')) { [void]$set.Add("$e/") }
        else { [void]$set.Add($e); if ($e -match '\.(exe|msi)$') { [void]$inst.Add($e) }; if ($e -match '\.exe$') { [void]$exes.Add($e) } }
    }
    @{ Entries = @($set); Installer = @($inst); Exes = @($exes) }
}

function Get-ProjectFile($name) { Join-Path $projDir ((($name -replace '[\\/:*?"<>|]', '_')) + '.json') }
function Get-PackageName($friend) { (($script:proj.name + '_' + $friend) -replace '[\\/:*?"<>|\s]', '_') + '.blip.zip' }

function New-Package($friend, $outFile, $hash) {
    $p = $script:proj
    $instv = ''; if (-not (Test-Portable $p.typ)) { $instv = $p.installer }
    $m = [ordered]@{
        format = 1; name = $p.name; von = (Get-AdminName); fuer = $friend; erstellt = (Get-Date -Format 'dd.MM.yyyy HH:mm')
        archiv = [IO.Path]::GetFileName($p.archiv); sha256 = $hash; groesse = (Get-Item -LiteralPath $p.archiv).Length; archivExtern = $true
        passwort = [string]$p.passwort; entpacker = ''; installer = $instv; installerTyp = $p.typ; parameter = $p.parameter
        installOrdner = $p.installOrdner; ordnerUebergeben = [bool]$p.uebergeben
        verknuepfung = [ordered]@{ exe = $p.vExe; name = $p.vName }
        online = [ordered]@{ url = $script:online.firebaseUrl; key = $script:online.firebaseKey }
        verschieben = @($p.regeln | Where-Object { $_.freund -eq $friend } | ForEach-Object { [ordered]@{ quelle = $_.quelle; ziel = $_.ziel } })
    }
    $unrar = $null
    if ($p.archiv -match '\.rar$') { $unrar = Get-UnrarPath; if ($unrar) { $m.entpacker = 'tools/UnRAR.exe' } }
    $json = ConvertTo-Json -InputObject $m -Depth 6
    if (Test-Path -LiteralPath $outFile) { Remove-Item -LiteralPath $outFile -Force }
    $z = [IO.Compression.ZipFile]::Open($outFile, [IO.Compression.ZipArchiveMode]::Create)
    try {
        $e = $z.CreateEntry('blip-paket.json'); $w = New-Object IO.StreamWriter($e.Open(), (New-Object Text.UTF8Encoding $false)); $w.Write($json); $w.Close()
        if ($unrar) { [void][IO.Compression.ZipFileExtensions]::CreateEntryFromFile($z, $unrar, 'tools/UnRAR.exe') }
    } finally { $z.Dispose() }
}

# ================================================================ Oberfläche (XAML)
$logoPath = Join-Path $AppDir 'logo.png'
if (-not (Test-Path $logoPath)) {
    $cacheDir = Join-Path $env:LOCALAPPDATA 'BlipTools'; $cp = Join-Path $cacheDir 'logo.png'
    if (Test-Path $cp) { $logoPath = $cp }
    elseif ($UpdateUrl) { try { New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null; Invoke-WebRequest -Uri ($UpdateUrl + 'app/logo.png') -OutFile $cp -UseBasicParsing -TimeoutSec 20; $logoPath = $cp } catch {} }
}
$logoXaml = ''
if (Test-Path $logoPath) { $logoXaml = "<Border.Background><ImageBrush ImageSource=`"$($logoPath.Replace('\','/'))`" Stretch=`"UniformToFill`"/></Border.Background>" }

$xamlStr = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="HMO Admin" Width="1180" Height="900" MinWidth="1000" MinHeight="760" Background="Transparent"
  WindowStartupLocation="CenterScreen" TextOptions.TextFormattingMode="Display" FontFamily="Segoe UI" Foreground="White">
  <Window.Resources>
    <SolidColorBrush x:Key="Muted" Color="#CBBEEA"/>
    <LinearGradientBrush x:Key="Accent" StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#5C7CFA" Offset="0"/><GradientStop Color="#A855F7" Offset="1"/></LinearGradientBrush>
    <Style TargetType="TextBlock"><Setter Property="Foreground" Value="White"/></Style>
    <Style x:Key="Cap" TargetType="TextBlock"><Setter Property="Foreground" Value="{StaticResource Muted}"/><Setter Property="FontSize" Value="11.5"/><Setter Property="FontWeight" Value="Bold"/></Style>
    <!-- Glas-Karte -->
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="CornerRadius" Value="18"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="18"/>
      <Setter Property="Background"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#662E1452" Offset="0"/><GradientStop Color="#66190A34" Offset="1"/></LinearGradientBrush></Setter.Value></Setter>
      <Setter Property="BorderBrush"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#80CBA6FF" Offset="0"/><GradientStop Color="#20CBA6FF" Offset="1"/></LinearGradientBrush></Setter.Value></Setter>
    </Style>
    <!-- Glas-Button mit Hover-Vergrößern -->
    <Style x:Key="Glass" TargetType="Button">
      <Setter Property="Foreground" Value="White"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Height" Value="38"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Grid x:Name="r" RenderTransformOrigin="0.5,0.5"><Grid.RenderTransform><ScaleTransform/></Grid.RenderTransform>
            <Border x:Name="b" CornerRadius="12" BorderThickness="1" Padding="16,0">
              <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#3AFFFFFF" Offset="0"/><GradientStop Color="#10FFFFFF" Offset="1"/></LinearGradientBrush></Border.Background>
              <Border.BorderBrush><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#90FFFFFF" Offset="0"/><GradientStop Color="#20FFFFFF" Offset="1"/></LinearGradientBrush></Border.BorderBrush>
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border></Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True">
              <Trigger.EnterActions><BeginStoryboard><Storyboard>
                <DoubleAnimation Storyboard.TargetName="r" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" To="1.07" Duration="0:0:0.2"><DoubleAnimation.EasingFunction><BackEase Amplitude="0.6" EasingMode="EaseOut"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                <DoubleAnimation Storyboard.TargetName="r" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" To="1.07" Duration="0:0:0.2"><DoubleAnimation.EasingFunction><BackEase Amplitude="0.6" EasingMode="EaseOut"/></DoubleAnimation.EasingFunction></DoubleAnimation>
              </Storyboard></BeginStoryboard></Trigger.EnterActions>
              <Trigger.ExitActions><BeginStoryboard><Storyboard>
                <DoubleAnimation Storyboard.TargetName="r" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" To="1" Duration="0:0:0.22"/>
                <DoubleAnimation Storyboard.TargetName="r" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" To="1" Duration="0:0:0.22"/>
              </Storyboard></BeginStoryboard></Trigger.ExitActions>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate></Setter.Value></Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource Glass}"/>
    <Style TargetType="TextBox"><Setter Property="Background" Value="#55160A2E"/><Setter Property="Foreground" Value="White"/><Setter Property="BorderBrush" Value="#55CBA6FF"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="6,4"/><Setter Property="Height" Value="30"/><Setter Property="CaretBrush" Value="White"/></Style>
    <Style TargetType="ComboBox"><Setter Property="Height" Value="30"/><Setter Property="Foreground" Value="Black"/></Style>
    <Style TargetType="CheckBox"><Setter Property="Foreground" Value="White"/><Setter Property="VerticalAlignment" Value="Center"/></Style>
  </Window.Resources>

  <Grid><Border><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#574B1D95" Offset="0"/><GradientStop Color="#57431276" Offset="0.5"/><GradientStop Color="#579A2BC0" Offset="1"/></LinearGradientBrush></Border.Background></Border><Grid Margin="16">
    <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

    <!-- Kopfzeile -->
    <Border Grid.Row="0" Style="{StaticResource Card}" Padding="16" Margin="0,0,0,12">
      <Grid>
        <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <Border Width="54" Height="54" CornerRadius="14" BorderThickness="1" BorderBrush="#60FFFFFF">$logoXaml</Border>
        <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="14,0,0,0">
          <TextBlock Text="HMO Admin" FontSize="24" FontWeight="SemiBold"/>
          <TextBlock Text="Pakete bauen und verschicken" Foreground="{StaticResource Muted}" FontSize="13"/>
        </StackPanel>
        <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
          <Border x:Name="pillOnline" CornerRadius="9" Background="#22FFFFFF" Padding="10,6" Margin="0,0,8,0"><TextBlock x:Name="lblOnline" Text="..." Foreground="{StaticResource Muted}" FontWeight="SemiBold"/></Border>
          <Border CornerRadius="9" Background="#22FFFFFF" Padding="10,6" Margin="0,0,10,0"><TextBlock x:Name="lblVer" Foreground="{StaticResource Muted}" FontWeight="SemiBold"/></Border>
          <Button x:Name="btnInstaller" Style="{StaticResource Glass}" Content="Installer bauen" Margin="0,0,8,0"/>
          <Button x:Name="btnPublish" Style="{StaticResource Primary}" Content="Update veröffentlichen" Margin="0,0,8,0"/>
          <Button x:Name="btnSettings" Style="{StaticResource Glass}" Content="Einstellungen"/>
        </StackPanel>
      </Grid>
    </Border>

    <!-- Programmzeile -->
    <StackPanel Grid.Row="1" Orientation="Horizontal" Margin="4,0,4,12">
      <TextBlock Text="Programm:" VerticalAlignment="Center" Margin="0,0,10,0"/>
      <ComboBox x:Name="cmbProj" Width="360" IsEditable="True" Margin="0,0,10,0"/>
      <Button x:Name="btnNew" Style="{StaticResource Glass}" Content="Neu" Width="80" Margin="0,0,8,0"/>
      <Button x:Name="btnSaveP" Style="{StaticResource Glass}" Content="Speichern" Width="110" Margin="0,0,8,0"/>
      <Button x:Name="btnDelP" Style="{StaticResource Glass}" Content="Löschen" Width="90"/>
    </StackPanel>

    <!-- Mitte -->
    <Grid Grid.Row="2">
      <Grid.ColumnDefinitions><ColumnDefinition Width="270"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>

      <!-- Freunde -->
      <Border Grid.Column="0" Style="{StaticResource Card}" Margin="0,0,12,0">
        <Grid>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <TextBlock Text="FREUNDE" Style="{StaticResource Cap}" Margin="4,0,0,10"/>
          <ListBox x:Name="lstF" Grid.Row="1" Background="Transparent" BorderThickness="0" ScrollViewer.HorizontalScrollBarVisibility="Disabled">
            <ListBox.ItemContainerStyle><Style TargetType="ListBoxItem"><Setter Property="Padding" Value="0"/><Setter Property="Margin" Value="0,2"/><Setter Property="Background" Value="Transparent"/><Setter Property="Template"><Setter.Value><ControlTemplate TargetType="ListBoxItem"><Border x:Name="bd" CornerRadius="10" Padding="6" Background="Transparent"><ContentPresenter/></Border><ControlTemplate.Triggers><Trigger Property="IsSelected" Value="True"><Setter TargetName="bd" Property="Background" Value="#33FFFFFF"/></Trigger><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#18FFFFFF"/></Trigger></ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style></ListBox.ItemContainerStyle>
            <ListBox.ItemTemplate><DataTemplate>
              <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
                <Grid Width="38" Height="38">
                  <Border CornerRadius="19"><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#5C7CFA" Offset="0"/><GradientStop Color="#A855F7" Offset="1"/></LinearGradientBrush></Border.Background></Border>
                  <TextBlock Text="{Binding Initial}" HorizontalAlignment="Center" VerticalAlignment="Center" FontWeight="SemiBold"/>
                  <Ellipse Width="11" Height="11" HorizontalAlignment="Right" VerticalAlignment="Bottom" Stroke="#1A1B21" StrokeThickness="2" Fill="{Binding Dot}"/>
                </Grid>
                <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="10,0,0,0">
                  <TextBlock Text="{Binding Display}" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                  <TextBlock Text="{Binding Sub}" Foreground="{StaticResource Muted}" FontSize="11" TextTrimming="CharacterEllipsis"/>
                </StackPanel>
              </Grid>
            </DataTemplate></ListBox.ItemTemplate>
          </ListBox>
          <TextBlock x:Name="lblFInfo" Grid.Row="2" Foreground="{StaticResource Muted}" FontSize="11" TextWrapping="Wrap" Margin="4,8" MinHeight="40"/>
          <Grid Grid.Row="3">
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <Button x:Name="btnQA" Grid.Row="0" Style="{StaticResource Glass}" Height="34" Margin="0,0,0,10" Visibility="Collapsed">
              <StackPanel Orientation="Horizontal"><TextBlock FontFamily="Segoe Fluent Icons,Segoe MDL2 Assets" Text="&#xE8F2;" Margin="0,0,8,0"/><TextBlock x:Name="lblQA" Text="Schnellhilfe verbinden"/></StackPanel></Button>
            <TextBox x:Name="txtF" Grid.Row="1" Margin="0,0,0,8"/>
            <StackPanel Grid.Row="2" Orientation="Horizontal">
              <Button x:Name="btnFAdd" Style="{StaticResource Glass}" Content="Hinzufügen" Width="118" Margin="0,0,8,0"/>
              <Button x:Name="btnFDel" Style="{StaticResource Glass}" Content="Entfernen" Width="100"/>
            </StackPanel>
          </Grid>
        </Grid>
      </Border>

      <!-- rechte Spalte -->
      <Grid Grid.Column="1">
        <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/></Grid.RowDefinitions>

        <Border Style="{StaticResource Card}" Margin="0,0,0,12">
          <StackPanel>
            <TextBlock Text="PROGRAMM (GILT FÜR ALLE FREUNDE GLEICH)" Style="{StaticResource Cap}" Margin="0,0,0,12"/>
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="180"/><ColumnDefinition Width="*"/><ColumnDefinition Width="200"/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition Height="38"/><RowDefinition Height="38"/><RowDefinition Height="38"/><RowDefinition Height="38"/><RowDefinition Height="38"/><RowDefinition Height="38"/><RowDefinition Height="38"/></Grid.RowDefinitions>
              <TextBlock Grid.Row="0" Text="Archiv (.rar / .zip / .7z):" VerticalAlignment="Center"/>
              <TextBox x:Name="txtArch" Grid.Row="0" Grid.Column="1" VerticalAlignment="Center"/>
              <Button x:Name="btnArch" Grid.Row="0" Grid.Column="2" Style="{StaticResource Glass}" Content="Durchsuchen..." Height="30" Margin="8,0,0,0"/>
              <TextBlock Grid.Row="1" Text="Archiv-Passwort:" VerticalAlignment="Center"/>
              <PasswordBox x:Name="txtPw" Grid.Row="1" Grid.Column="1" VerticalAlignment="Center" Height="30" Background="#22000000" Foreground="White" BorderBrush="#40FFFFFF"/>
              <CheckBox x:Name="chkPwShow" Grid.Row="1" Grid.Column="2" Content="Passwort anzeigen"/>
              <TextBox x:Name="txtPwPlain" Grid.Row="1" Grid.Column="1" VerticalAlignment="Center" Visibility="Collapsed"/>
              <TextBlock Grid.Row="2" Text="Installer im Archiv:" VerticalAlignment="Center"/>
              <ComboBox x:Name="cmbInst" Grid.Row="2" Grid.Column="1" IsEditable="True" VerticalAlignment="Center"/>
              <TextBlock Grid.Row="3" Text="Installer-Typ:" VerticalAlignment="Center"/>
              <ComboBox x:Name="cmbType" Grid.Row="3" Grid.Column="1" VerticalAlignment="Center"/>
              <TextBlock Grid.Row="4" Text="Parameter (still):" VerticalAlignment="Center"/>
              <TextBox x:Name="txtParam" Grid.Row="4" Grid.Column="1" VerticalAlignment="Center"/>
              <TextBlock Grid.Row="5" Text="Installationsordner:" VerticalAlignment="Center"/>
              <TextBox x:Name="txtDir" Grid.Row="5" Grid.Column="1" VerticalAlignment="Center"/>
              <CheckBox x:Name="chkPass" Grid.Row="5" Grid.Column="2" Content="an Installer übergeben"/>
              <TextBlock Grid.Row="6" Text="Verknüpfung auf (Exe):" VerticalAlignment="Center"/>
              <ComboBox x:Name="cmbVExe" Grid.Row="6" Grid.Column="1" IsEditable="True" VerticalAlignment="Center"/>
            </Grid>
            <Grid Margin="0,8,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="180"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="Name der Verknüpfung:" VerticalAlignment="Center"/>
              <TextBox x:Name="txtVName" Grid.Column="1" Height="30"/>
            </Grid>
            <TextBlock Foreground="{StaticResource Muted}" FontSize="11" TextWrapping="Wrap" Margin="0,8,0,0"
              Text="Platzhalter: {Games} = Spiele-Ordner des Freundes. {ProgramFiles} {LocalAppData} {AppData} {Desktop}. Installationsordner leer = nach der Installation erkennen. Portable: z.B. {Games}\MeinSpiel."/>
          </StackPanel>
        </Border>

        <Border Grid.Row="1" Style="{StaticResource Card}">
          <Grid>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock x:Name="lblRules" Grid.Row="0" Text="DATEIEN VERSCHIEBEN - ERST LINKS EINEN FREUND WÄHLEN" Style="{StaticResource Cap}" Margin="0,0,0,10"/>
            <Grid Grid.Row="1">
              <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="12"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <DockPanel Grid.Column="0">
                <TextBlock DockPanel.Dock="Top" Text="Inhalt des Archivs (Doppelklick = Regel)" Foreground="{StaticResource Muted}" FontSize="11" Margin="0,0,0,4"/>
                <ListBox x:Name="lstA" Background="#18000000" BorderThickness="0" Foreground="White"/>
              </DockPanel>
              <DataGrid x:Name="grid" Grid.Column="2" AutoGenerateColumns="False" Background="#44140826" BorderThickness="0" GridLinesVisibility="Horizontal" HeadersVisibility="Column" RowBackground="Transparent" CanUserAddRows="True" Foreground="White">
                <DataGrid.Columns>
                  <DataGridTextColumn Header="Quelle im Archiv" Binding="{Binding Quelle}" Width="*"/>
                  <DataGridTextColumn Header="Ziel (leer = Installationsordner)" Binding="{Binding Ziel}" Width="*"/>
                </DataGrid.Columns>
              </DataGrid>
            </Grid>
            <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,10,0,0">
              <Button x:Name="btnRDel" Style="{StaticResource Glass}" Content="Regel löschen" Width="130" Margin="0,0,8,0"/>
              <Button x:Name="btnRAll" Style="{StaticResource Glass}" Content="Regeln für alle Freunde" Width="200"/>
            </StackPanel>
          </Grid>
        </Border>
      </Grid>
    </Grid>

    <!-- unten -->
    <Grid Grid.Row="3" Margin="0,12,0,0">
      <StackPanel Orientation="Horizontal">
        <Button x:Name="btnBuild" Style="{StaticResource Primary}" Content="Paket für ausgewählten Freund bauen" Height="44" Padding="20,0" Margin="0,0,12,0"/>
        <Button x:Name="btnBuildAll" Style="{StaticResource Glass}" Content="Pakete für alle Freunde bauen" Height="44" Padding="20,0"/>
        <TextBlock x:Name="lblStatus" Foreground="{StaticResource Muted}" VerticalAlignment="Center" Margin="16,0,0,0"/>
      </StackPanel>
    </Grid>
  </Grid>
  </Grid>
</Window>
"@

try { $win = [Windows.Markup.XamlReader]::Parse($xamlStr) }
catch { $ix = $_.Exception; while ($ix.InnerException) { $ix = $ix.InnerException }; [void][System.Windows.Forms.MessageBox]::Show("Oberfläche konnte nicht geladen werden:`n`n$($ix.Message)", 'HMO Admin', 'OK', 'Error'); exit 3 }
function E($n) { $win.FindName($n) }
$cmbProj = E cmbProj; $btnNew = E btnNew; $btnSaveP = E btnSaveP; $btnDelP = E btnDelP
$lstF = E lstF; $txtF = E txtF; $btnFAdd = E btnFAdd; $btnFDel = E btnFDel; $lblFInfo = E lblFInfo
$txtArch = E txtArch; $btnArch = E btnArch; $txtPw = E txtPw; $txtPwPlain = E txtPwPlain; $chkPwShow = E chkPwShow
$cmbInst = E cmbInst; $cmbType = E cmbType; $txtParam = E txtParam; $txtDir = E txtDir; $chkPass = E chkPass
$cmbVExe = E cmbVExe; $txtVName = E txtVName; $lstA = E lstA; $grid = E grid; $lblRules = E lblRules
$btnRDel = E btnRDel; $btnRAll = E btnRAll; $btnBuild = E btnBuild; $btnBuildAll = E btnBuildAll; $lblStatus = E lblStatus
$btnInstaller = E btnInstaller; $btnPublish = E btnPublish; $btnSettings = E btnSettings
$btnQA = E btnQA; $lblQA = E lblQA
$lblOnline = E lblOnline; $lblVer = E lblVer
$lblVer.Text = "v$AppVersion"

foreach ($k in $types.Keys) { [void]$cmbType.Items.Add($k) }
$script:friendItems = New-Object System.Collections.ObjectModel.ObservableCollection[object]
$lstF.ItemsSource = $script:friendItems
$script:ruleItems = New-Object System.Collections.ObjectModel.ObservableCollection[object]
$grid.ItemsSource = $script:ruleItems

function Set-Status($t) { $lblStatus.Text = $t; [System.Windows.Forms.Application]::DoEvents() }
function Get-Pw { if ($txtPwPlain.Visibility -eq 'Visible') { $txtPwPlain.Text } else { $txtPw.Password } }
function Set-Pw($v) { $txtPw.Password = $v; $txtPwPlain.Text = $v }

# ---------------- Freunde-Liste
function Format-Ago([double]$sec) { if ($sec -lt 90) { 'gerade eben' } elseif ($sec -lt 3600) { "vor $([int]($sec/60)) Min." } elseif ($sec -lt 86400) { "vor $([int]($sec/3600)) Std." } else { "vor $([int]($sec/86400)) Tagen" } }
function Get-FriendState([string]$n) {
    $s = $script:status[$n]
    if (-not $s) { return @{ On = $false; Known = $false; S = $null; Age = 0 } }
    $age = ([DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds() - [double]$s.seen) / 1000
    @{ On = ([bool]$s.online -and $age -lt 90); Known = $true; S = $s; Age = $age }
}
$script:friendNames = New-Object System.Collections.ArrayList
function Refresh-Friends {
    $sel = $null; if ($lstF.SelectedItem) { $sel = $lstF.SelectedItem.Name }
    $script:friendItems.Clear()
    foreach ($n in $script:friendNames) {
        $st = Get-FriendState $n
        $dot = '#556070'; $sub = 'noch nie online'
        if ($st.Known) { if ($st.On) { $dot = '#34D399'; $sub = 'online'; if ($st.S.state -and $st.S.state -ne 'bereit') { $sub = [string]$st.S.state }; $sub += "  ·  v$($st.S.version)" } else { $dot = '#8A91A0'; $sub = 'offline  ·  ' + (Format-Ago $st.Age) } }
        $disp = $n; if ($st.Known -and $st.S.nick -and ([string]$st.S.nick) -ne $n) { $disp = "$n ($([string]$st.S.nick))" }
        $o = [pscustomobject]@{ Name = $n; Display = $disp; Initial = $n.Substring(0, 1).ToUpper(); Sub = $sub; Dot = $dot }
        [void]$script:friendItems.Add($o)
        if ($n -eq $sel) { $lstF.SelectedItem = $o }
    }
}
function Save-Friends { ConvertTo-Json -InputObject @($script:friendNames) | Set-Content $friendsFile -Encoding UTF8 }
function Load-Friends {
    $script:friendNames.Clear()
    if (Test-Path $friendsFile) { try { $names = Get-Content $friendsFile -Raw | ConvertFrom-Json; foreach ($n in @($names)) { if ($n) { [void]$script:friendNames.Add([string]$n) } } } catch {} }
    Refresh-Friends
}

# ---------------- Projekt <-> UI
function Save-Rules {
    if (-not $script:currentFriend) { return }
    $keep = @($script:proj.regeln | Where-Object { $_.freund -ne $script:currentFriend })
    $script:proj.regeln = New-Object System.Collections.ArrayList
    foreach ($k in $keep) { [void]$script:proj.regeln.Add($k) }
    foreach ($row in $script:ruleItems) {
        $q = ([string]$row.Quelle).Trim(); if (-not $q) { continue }
        [void]$script:proj.regeln.Add(@{ freund = $script:currentFriend; quelle = $q; ziel = ([string]$row.Ziel).Trim() })
    }
}
function Show-Rules {
    $script:ruleItems.Clear()
    $f = $script:currentFriend
    if ($f) { $lblRules.Text = "DATEIEN VERSCHIEBEN FÜR: $($f.ToUpper())" } else { $lblRules.Text = 'DATEIEN VERSCHIEBEN - ERST LINKS EINEN FREUND WÄHLEN' }
    $grid.IsEnabled = [bool]$f
    if ($f) { foreach ($r in $script:proj.regeln) { if ($r.freund -eq $f) { [void]$script:ruleItems.Add([pscustomobject]@{ Quelle = [string]$r.quelle; Ziel = [string]$r.ziel }) } } }
}
function Update-ArchiveList {
    $lstA.Items.Clear(); $cmbInst.Items.Clear(); $cmbVExe.Items.Clear()
    $res = Get-ArchiveEntries ($txtArch.Text.Trim()) (Get-Pw)
    if (-not $res) { if ($txtArch.Text.Trim()) { [void]$lstA.Items.Add('(Inhalt nicht lesbar - Passwort? sonst Pfade von Hand)') }; return }
    foreach ($e in $res.Entries) { [void]$lstA.Items.Add($e) }
    foreach ($e in $res.Installer) { [void]$cmbInst.Items.Add($e) }
    foreach ($e in $res.Exes) { [void]$cmbVExe.Items.Add($e) }
}
function Read-UI {
    Save-Rules
    $p = $script:proj
    $p.name = $cmbProj.Text.Trim(); $p.archiv = $txtArch.Text.Trim(); $p.passwort = (Get-Pw); $p.installer = $cmbInst.Text.Trim()
    $p.typ = $types[[string]$cmbType.SelectedItem][0]; $p.parameter = $txtParam.Text
    $p.installOrdner = $txtDir.Text.Trim(); $p.uebergeben = [bool]$chkPass.IsChecked
    $p.vExe = $cmbVExe.Text.Trim(); $p.vName = $txtVName.Text.Trim()
}
function Write-UI {
    $script:loading = $true
    $p = $script:proj
    $cmbProj.Text = $p.name; $txtArch.Text = $p.archiv; Set-Pw $p.passwort
    Update-ArchiveList
    $cmbInst.Text = $p.installer; $cmbType.SelectedItem = Get-TypeName $p.typ
    $txtParam.Text = $p.parameter; $txtDir.Text = $p.installOrdner; $chkPass.IsChecked = [bool]$p.uebergeben
    $cmbVExe.Text = $p.vExe; $txtVName.Text = $p.vName
    $cmbInst.IsEnabled = -not (Test-Portable $p.typ); $chkPass.IsEnabled = @('inno', 'nsis', 'msi') -contains $p.typ
    Show-Rules
    $script:loading = $false
}
function Update-ProjList { $cur = $cmbProj.Text; $script:loading = $true; $cmbProj.Items.Clear(); Get-ChildItem $projDir -Filter *.json | ForEach-Object { [void]$cmbProj.Items.Add($_.BaseName) }; $cmbProj.Text = $cur; $script:loading = $false }
function Save-Project {
    Read-UI
    if (-not $script:proj.name) { [void][System.Windows.Forms.MessageBox]::Show('Bitte oben einen Programmnamen eingeben.', 'Speichern'); return $false }
    ConvertTo-Json -InputObject $script:proj -Depth 5 | Set-Content (Get-ProjectFile $script:proj.name) -Encoding UTF8
    Update-ProjList; Set-Status "Gespeichert: $($script:proj.name)"; $true
}
function Open-Project($name) {
    $f = Get-ProjectFile $name; if (-not (Test-Path $f)) { return }
    $j = Get-Content $f -Raw | ConvertFrom-Json; $p = New-Project
    foreach ($k in @('name', 'archiv', 'passwort', 'installer', 'typ', 'parameter', 'installOrdner', 'uebergeben', 'vExe', 'vName', 'hashFuer', 'hash')) { if ($null -ne $j.$k) { $p[$k] = $j.$k } }
    foreach ($r in @($j.regeln)) { if ($r) { [void]$p.regeln.Add(@{ freund = $r.freund; quelle = $r.quelle; ziel = [string]$r.ziel }) } }
    $script:proj = $p; Write-UI; Set-Status "Geladen: $name"
}
function Get-ArchiveHash {
    $p = $script:proj; $fi = Get-Item -LiteralPath $p.archiv
    $key = "$($fi.FullName)|$($fi.Length)|$($fi.LastWriteTimeUtc.Ticks)"
    if ($p.hashFuer -ne $key -or -not $p.hash) { $p.hash = Get-HashWithProgress $fi.FullName { param($pct) Set-Status "Berechne Prüfsumme... $pct %" }; $p.hashFuer = $key; [void](Save-Project) }
    $p.hash
}
function Test-Project {
    Read-UI; $p = $script:proj
    if (-not $p.name) { return 'Bitte oben einen Programmnamen eingeben.' }
    if (-not $p.archiv -or -not (Test-Path -LiteralPath $p.archiv)) { return 'Das Archiv wurde nicht gefunden.' }
    if (-not (Test-Portable $p.typ) -and -not $p.installer) { return 'Bitte die Installer-Datei im Archiv auswählen.' }
    if ((Test-Portable $p.typ) -and -not $p.installOrdner) { return 'Bei Portable muss ein Zielordner angegeben werden, z.B. {Games}\' + $p.name }
    ''
}

# ---------------- Online-Status der Freunde
function Update-FriendInfo {
    $n = $null; if ($lstF.SelectedItem) { $n = $lstF.SelectedItem.Name }
    if (-not $n) { $lblFInfo.Text = ''; return }
    $st = Get-FriendState $n
    if (-not $st.Known) { $lblFInfo.Text = "$n hat den Empfänger noch nicht gestartet oder noch kein Paket bekommen."; return }
    $s = $st.S
    $l = if ($st.On) { '● Online' } else { '○ Offline (' + (Format-Ago $st.Age) + ')' }
    $l += "  ·  v$($s.version)"; if ($s.admin) { $l += '  ·  Admin' }
    if ($s.nick -and $s.nick -ne $n) { $l = "Nickname: $($s.nick)`n" + $l }
    $inst = @($s.installed | Where-Object { $_ })
    if ($inst.Count -gt 0) { $l += "`nInstalliert: " + ($inst -join ', ') } else { $l += "`nNoch nichts installiert" }
    if ($s.helpRequest) { $l += "`n⚡ hat IT-Hilfe angefordert!"; $lblQA.Text = 'IT-Hilfe: Code schicken'; $btnQA.Visibility = 'Visible' } else { $btnQA.Visibility = 'Collapsed' }
    $lblFInfo.Text = $l
}
function Update-Status {
    $o = $script:online
    if (-not $o.firebaseUrl -or -not $o.firebaseKey) { $lblOnline.Text = '○  Online-Status aus'; return }
    try { $res = Invoke-RestMethod -Uri "$($o.firebaseUrl.TrimEnd('/'))/$($o.firebaseKey)/status.json" -TimeoutSec 5 -UseBasicParsing }
    catch { $lblOnline.Text = '●  Keine Verbindung'; return }
    $new = @{}; if ($res) { foreach ($pp in $res.PSObject.Properties) { if ($pp.Value.name) { $new[[string]$pp.Value.name] = $pp.Value } } }
    $script:status = $new
    # IT-Hilfe-Anfragen erkennen und benachrichtigen (beim ersten Durchlauf nur merken, nicht melden)
    foreach ($nm in $new.Keys) {
        $hr = [string]$new[$nm].helpRequest
        if ($hr -and $hr -ne '0') {
            if ($script:firstStatus) { $script:notifiedHelp[$nm] = $hr }
            elseif ($script:notifiedHelp[$nm] -ne $hr) {
                $script:notifiedHelp[$nm] = $hr
                $disp = $nm; if ($new[$nm].nick) { $disp = [string]$new[$nm].nick }
                try { [System.Media.SystemSounds]::Exclamation.Play() } catch {}
                if ($script:adminNotify) { $script:adminNotify.ShowBalloonTip(9000, 'IT-Hilfe angefordert', "$disp braucht Hilfe. In HMO Admin den Freund auswählen und auf 'IT-Hilfe: Code schicken' klicken.", 'Info') }
            }
        }
    }
    $script:firstStatus = $false
    $on = @($script:friendNames | Where-Object { (Get-FriendState ([string]$_)).On }).Count
    $lblOnline.Text = "●  $on von $($script:friendNames.Count) online"
    Refresh-Friends; Update-FriendInfo
}

# ---------------- Ereignisse
$cmbProj.Add_KeyUp({ param($s, $e) if ($e.Key -eq 'Enter') { Open-Project $cmbProj.Text.Trim() } })
$cmbProj.Add_DropDownClosed({ if (-not $script:loading -and $cmbProj.SelectedItem) { Open-Project ([string]$cmbProj.SelectedItem) } })
$btnNew.Add_Click({ $script:proj = New-Project; Write-UI; Set-Status 'Neues Programm' })
$btnSaveP.Add_Click({ [void](Save-Project) })
$btnDelP.Add_Click({
    $n = $cmbProj.Text.Trim(); $f = Get-ProjectFile $n
    if (-not $n -or -not (Test-Path $f)) { return }
    if ([System.Windows.Forms.MessageBox]::Show("Programm '$n' löschen?", 'Löschen', 'YesNo', 'Question') -eq 'Yes') { Remove-Item $f; $script:proj = New-Project; Write-UI; Update-ProjList }
})
$chkPwShow.Add_Click({
    if ($chkPwShow.IsChecked) { $txtPwPlain.Text = $txtPw.Password; $txtPwPlain.Visibility = 'Visible'; $txtPw.Visibility = 'Collapsed' }
    else { $txtPw.Password = $txtPwPlain.Text; $txtPw.Visibility = 'Visible'; $txtPwPlain.Visibility = 'Collapsed' }
})
$txtPw.Add_LostFocus({ if (-not $script:loading) { Update-ArchiveList } })
$txtPwPlain.Add_LostFocus({ if (-not $script:loading) { Update-ArchiveList } })
$cmbType.Add_SelectionChanged({
    if ($script:loading) { return }
    $tv = $types[[string]$cmbType.SelectedItem]; $txtParam.Text = $tv[1]
    $cmbInst.IsEnabled = -not (Test-Portable $tv[0]); $chkPass.IsEnabled = @('inno', 'nsis', 'msi') -contains $tv[0]
    if ((Test-Portable $tv[0]) -and -not $txtDir.Text.Trim()) { $n = $cmbProj.Text.Trim(); if (-not $n) { $n = 'Spiel' }; $txtDir.Text = '{Games}\' + ($n -replace '[\\/:*?"<>|]', '_') }
})
$btnArch.Add_Click({
    $d = New-Object System.Windows.Forms.OpenFileDialog; $d.Filter = 'Archive (*.rar;*.zip;*.7z)|*.rar;*.zip;*.7z|Alle Dateien|*.*'
    if ($d.ShowDialog() -eq 'OK') { $txtArch.Text = $d.FileName; Update-ArchiveList; if ($cmbInst.Items.Count -gt 0 -and -not $cmbInst.Text) { $cmbInst.SelectedIndex = 0 }; if (-not $cmbProj.Text) { $cmbProj.Text = [IO.Path]::GetFileNameWithoutExtension($d.FileName) } }
})
$lstA.Add_MouseDoubleClick({
    if (-not $script:currentFriend) { [void][System.Windows.Forms.MessageBox]::Show('Bitte zuerst links einen Freund auswählen.', 'Regel'); return }
    $s = [string]$lstA.SelectedItem; if (-not $s -or $s.StartsWith('(')) { return }
    [void]$script:ruleItems.Add([pscustomobject]@{ Quelle = $s.TrimEnd('/'); Ziel = '' })
})
$btnRDel.Add_Click({ if ($grid.SelectedItem) { [void]$script:ruleItems.Remove($grid.SelectedItem) } })
$btnRAll.Add_Click({
    if (-not $script:currentFriend) { return }
    Save-Rules
    $src = @($script:proj.regeln | Where-Object { $_.freund -eq $script:currentFriend })
    if ([System.Windows.Forms.MessageBox]::Show("Die Regeln von $($script:currentFriend) für ALLE Freunde übernehmen?", 'Übernehmen', 'YesNo', 'Question') -ne 'Yes') { return }
    $script:proj.regeln = New-Object System.Collections.ArrayList
    foreach ($f in $script:friendNames) { foreach ($r in $src) { [void]$script:proj.regeln.Add(@{ freund = [string]$f; quelle = $r.quelle; ziel = $r.ziel }) } }
    Set-Status 'Regeln für alle übernommen (noch speichern).'
})
$lstF.Add_SelectionChanged({
    Save-Rules
    $script:currentFriend = $null; if ($lstF.SelectedItem) { $script:currentFriend = $lstF.SelectedItem.Name }
    Show-Rules; Update-FriendInfo
})
$btnFAdd.Add_Click({
    $n = $txtF.Text.Trim(); if (-not $n -or $script:friendNames.Contains($n)) { return }
    [void]$script:friendNames.Add($n); $txtF.Clear(); Save-Friends; Refresh-Friends
    foreach ($it in $script:friendItems) { if ($it.Name -eq $n) { $lstF.SelectedItem = $it } }
})
$txtF.Add_KeyUp({ param($s, $e) if ($e.Key -eq 'Enter') { $btnFAdd.RaiseEvent((New-Object System.Windows.RoutedEventArgs ([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))) } })
$btnFDel.Add_Click({
    $n = $null; if ($lstF.SelectedItem) { $n = $lstF.SelectedItem.Name }; if (-not $n) { return }
    if ([System.Windows.Forms.MessageBox]::Show("'$n' aus der Freundesliste entfernen?", 'Entfernen', 'YesNo', 'Question') -ne 'Yes') { return }
    $script:currentFriend = $null; $script:friendNames.Remove($n); Save-Friends; Refresh-Friends; Show-Rules
})
$btnQA.Add_Click({
    $n = $null; if ($lstF.SelectedItem) { $n = $lstF.SelectedItem.Name }; if (-not $n) { return }
    [void](Start-QuickAssist)
    Add-Type -AssemblyName Microsoft.VisualBasic
    $code = [Microsoft.VisualBasic.Interaction]::InputBox("Die Windows-Schnellhilfe wurde geöffnet.`n`nKlicke dort auf 'Andere Person unterstützen', hol dir den Sicherheitscode und gib ihn hier ein. Er wird an $n übertragen:", 'Code an Freund schicken', '')
    if ($code) { if (Send-AdminCode $n ($code.Trim())) { [void][System.Windows.Forms.MessageBox]::Show("Code an $n geschickt. Bei ihm öffnet sich gleich die Schnellhilfe mit dem Code.", 'Gesendet') } else { [void][System.Windows.Forms.MessageBox]::Show('Konnte nicht gesendet werden (keine Verbindung).', 'Fehler') } }
})

function Test-Repo {
    $d = $script:online.repoDir
    if ($d -and (Test-Path (Join-Path $d 'app\BlipEmpfaenger.ps1')) -and (Test-Path (Join-Path $d '.git'))) { return $true }
    [void][System.Windows.Forms.MessageBox]::Show('Bitte in den Einstellungen den Projektordner (Git-Repository mit app\ und build\) angeben.', 'Projektordner fehlt', 'OK', 'Warning'); $false
}
$btnBuild.Add_Click({
    $err = Test-Project; if ($err) { [void][System.Windows.Forms.MessageBox]::Show($err, 'Paket bauen'); return }
    $f = $script:currentFriend; if (-not $f) { [void][System.Windows.Forms.MessageBox]::Show('Bitte links einen Freund auswählen.', 'Paket bauen'); return }
    [void](Save-Project)
    $d = New-Object System.Windows.Forms.SaveFileDialog; $d.Filter = 'Blip-Paket (*.blip.zip)|*.blip.zip'; $d.FileName = Get-PackageName $f; $d.InitialDirectory = Split-Path $script:proj.archiv
    if ($d.ShowDialog() -ne 'OK') { return }
    try { $hash = Get-ArchiveHash; New-Package $f $d.FileName $hash; Set-Status "Fertig: $([IO.Path]::GetFileName($d.FileName))"; Start-Process explorer.exe "/select,`"$($d.FileName)`""
        [void][System.Windows.Forms.MessageBox]::Show("Schicke $f per Blip BEIDE Dateien:`n`n  1. $([IO.Path]::GetFileName($d.FileName))`n  2. $([IO.Path]::GetFileName($script:proj.archiv))", 'Paket fertig', 'OK', 'Information') }
    catch { [void][System.Windows.Forms.MessageBox]::Show("Fehler: $($_.Exception.Message)", 'Paket bauen', 'OK', 'Error') }
})
$btnBuildAll.Add_Click({
    $err = Test-Project; if ($err) { [void][System.Windows.Forms.MessageBox]::Show($err, 'Pakete bauen'); return }
    if ($script:friendNames.Count -eq 0) { return }
    [void](Save-Project)
    $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.SelectedPath = Split-Path $script:proj.archiv
    if ($d.ShowDialog() -ne 'OK') { return }
    try { $hash = Get-ArchiveHash; foreach ($f in $script:friendNames) { Set-Status "Baue Paket für $f..."; New-Package ([string]$f) (Join-Path $d.SelectedPath (Get-PackageName ([string]$f))) $hash }
        Set-Status "$($script:friendNames.Count) Pakete erstellt."; Start-Process explorer.exe $d.SelectedPath
        [void][System.Windows.Forms.MessageBox]::Show("Schicke jedem Freund sein Paket UND das Archiv $([IO.Path]::GetFileName($script:proj.archiv)).", 'Pakete fertig', 'OK', 'Information') }
    catch { [void][System.Windows.Forms.MessageBox]::Show("Fehler: $($_.Exception.Message)", 'Pakete bauen', 'OK', 'Error') }
})
$btnPublish.Add_Click({
    if (-not (Test-Repo)) { return }
    $d = $script:online.repoDir; $cur = (Get-Content (Join-Path $d 'app\version.txt') -Raw).Trim(); $v = [version]$cur; $next = "$($v.Major).$($v.Minor).$($v.Build + 1)"
    Add-Type -AssemblyName Microsoft.VisualBasic
    $new = [Microsoft.VisualBasic.Interaction]::InputBox("Aktuelle Version: $cur`n`nNeue Version:", 'Update veröffentlichen', $next)
    if (-not $new) { return }
    if (-not (Test-NewerVersion $new $cur)) { [void][System.Windows.Forms.MessageBox]::Show('Die neue Version muss größer sein.', 'Update'); return }
    try {
        [IO.File]::WriteAllText((Join-Path $d 'app\version.txt'), $new)
        $files = [ordered]@{}; foreach ($f in 'BlipEmpfaenger.ps1', 'BlipAdmin.ps1', 'logo.png') { if (Test-Path (Join-Path $d "app\$f")) { $files[$f] = (Get-FileHash -LiteralPath (Join-Path $d "app\$f") -Algorithm SHA256).Hash } }
        $vj = ConvertTo-Json -InputObject ([ordered]@{ version = $new; datum = (Get-Date -Format 'yyyy-MM-dd HH:mm'); files = $files }) -Depth 4
        [IO.File]::WriteAllText((Join-Path $d 'version.json'), $vj, (New-Object Text.UTF8Encoding $false))
        $out = @(); $out += & git -C $d add -A 2>&1; $out += & git -C $d commit -m "Version $new" 2>&1; $out += & git -C $d push origin HEAD:main 2>&1
        if ($LASTEXITCODE -ne 0) { throw ("git push fehlgeschlagen:`n" + (($out | Select-Object -Last 8) -join "`n")) }
        Set-Status "Version $new veröffentlicht."
        [void][System.Windows.Forms.MessageBox]::Show("Version $new ist online. Deine Freunde bekommen sie automatisch.", 'Update veröffentlicht', 'OK', 'Information')
    } catch { [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Update', 'OK', 'Error') }
})
$btnInstaller.Add_Click({
    if (-not (Test-Repo)) { return }
    $d = $script:online.repoDir; Set-Status 'Baue Installer...'
    try { $null = & (Join-Path $d 'build\Build.ps1') *>&1 } catch { [void][System.Windows.Forms.MessageBox]::Show($_.Exception.Message, 'Installer bauen', 'OK', 'Error'); return }
    Set-Status 'Installer fertig.'; Start-Process explorer.exe (Join-Path $d 'dist')
})
$btnSettings.Add_Click({
    $sx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" Title="Einstellungen" Width="640" Height="410" Background="#1A1B21" Foreground="White" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI">
  <StackPanel Margin="20">
    <TextBlock Text="Einstellungen" FontSize="16" FontWeight="SemiBold" Margin="0,0,0,14"/>
    <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="160"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions><Grid.RowDefinitions><RowDefinition Height="40"/><RowDefinition Height="40"/><RowDefinition Height="40"/><RowDefinition Height="40"/><RowDefinition Height="40"/></Grid.RowDefinitions>
      <TextBlock Text="Mein Nickname" VerticalAlignment="Center"/><TextBox x:Name="s_nick" Grid.Column="1" VerticalAlignment="Center" Height="28"/>
      <TextBlock Grid.Row="1" Text="Firebase-Datenbank" VerticalAlignment="Center"/><TextBox x:Name="s_fu" Grid.Row="1" Grid.Column="1" VerticalAlignment="Center" Height="28"/>
      <TextBlock Grid.Row="2" Text="Geheimer Schlüssel" VerticalAlignment="Center"/><TextBox x:Name="s_fk" Grid.Row="2" Grid.Column="1" VerticalAlignment="Center" Height="28" IsReadOnly="True"/>
      <TextBlock Grid.Row="3" Text="GitHub-Repository" VerticalAlignment="Center"/><TextBox x:Name="s_ru" Grid.Row="3" Grid.Column="1" VerticalAlignment="Center" Height="28"/>
      <TextBlock Grid.Row="4" Text="Projektordner" VerticalAlignment="Center"/><TextBox x:Name="s_rd" Grid.Row="4" Grid.Column="1" VerticalAlignment="Center" Height="28"/>
    </Grid>
    <TextBlock Foreground="#9AA3B2" FontSize="11" TextWrapping="Wrap" Margin="0,10" Text="Dein Nickname steht als Absender in den Paketen. Der Schlüssel steckt in jedem Paket und landet nie auf GitHub."/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,10,0,0">
      <Button x:Name="s_cancel" Content="Abbrechen" Width="110" Height="34" Margin="0,0,10,0"/><Button x:Name="s_ok" Content="Speichern" Width="130" Height="34"/>
    </StackPanel>
  </StackPanel>
</Window>
"@
    $sw = [Windows.Markup.XamlReader]::Parse($sx); $sw.Owner = $win
    $sw.FindName('s_nick').Text = $script:online.nick; $sw.FindName('s_fu').Text = $script:online.firebaseUrl; $sw.FindName('s_fk').Text = $script:online.firebaseKey
    $sw.FindName('s_ru').Text = $script:online.repoUrl; $sw.FindName('s_rd').Text = $script:online.repoDir
    $sw.FindName('s_cancel').Add_Click({ $sw.Close() })
    $sw.FindName('s_ok').Add_Click({ $script:online.nick = $sw.FindName('s_nick').Text.Trim(); $script:online.firebaseUrl = $sw.FindName('s_fu').Text.Trim(); $script:online.repoUrl = $sw.FindName('s_ru').Text.Trim(); $script:online.repoDir = $sw.FindName('s_rd').Text.Trim(); Save-Online; $sw.Close(); Update-Status })
    [void]$sw.ShowDialog()
})

# ---------------- Glas aktivieren + Start
# Foto als Fenster-Icon + Benachrichtigungs-Icon (für IT-Hilfe-Meldungen)
try { if (Test-Path $logoPath) { $bi = New-Object System.Windows.Media.Imaging.BitmapImage; $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.UriSource = [Uri]$logoPath; $bi.EndInit(); $bi.Freeze(); $win.Icon = $bi } } catch {}
$script:adminNotify = New-Object System.Windows.Forms.NotifyIcon
try { if (Test-Path $logoPath) { $tb = New-Object System.Drawing.Bitmap $logoPath; $script:adminNotify.Icon = [System.Drawing.Icon]::FromHandle($tb.GetHicon()) } else { $script:adminNotify.Icon = [System.Drawing.SystemIcons]::Application } } catch { $script:adminNotify.Icon = [System.Drawing.SystemIcons]::Application }
$script:adminNotify.Text = 'HMO Admin'; $script:adminNotify.Visible = $true
$script:adminNotify.Add_BalloonTipClicked({ $win.Activate() | Out-Null })

$win.Add_SourceInitialized({
    $h = (New-Object System.Windows.Interop.WindowInteropHelper $win).Handle
    [System.Windows.Interop.HwndSource]::FromHwnd($h).CompositionTarget.BackgroundColor = [System.Windows.Media.Colors]::Transparent
    $dark = 1; [void][Blip.Glass]::DwmSetWindowAttribute($h, 20, [ref]$dark, 4)
    $m = New-Object Blip.Glass+MARGINS; $m.L = -1; $m.R = -1; $m.T = -1; $m.B = -1; [void][Blip.Glass]::DwmExtendFrameIntoClientArea($h, [ref]$m)
    $bd = 3; [void][Blip.Glass]::DwmSetWindowAttribute($h, 38, [ref]$bd, 4)

    try { if (Test-Path $logoPath) { $tbmp = New-Object System.Drawing.Bitmap $logoPath; $hic = $tbmp.GetHicon(); [void][Blip.Glass]::SendMessage($h, 0x80, [IntPtr]1, $hic); [void][Blip.Glass]::SendMessage($h, 0x80, [IntPtr]0, $hic) } } catch {}
})
$script:statusTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:statusTimer.Interval = [TimeSpan]::FromSeconds(15)
$script:statusTimer.Add_Tick({ Update-Status })
$win.Add_Loaded({
    Load-Friends; Update-ProjList; Write-UI
    Update-Status; $script:statusTimer.Start()
    $info = Get-UpdateInfo
    if ($info) { $lblVer.Text = "Update auf v$($info.version)..."; try { $mode = Install-AppUpdate $info @('BlipAdmin.ps1', 'logo.png'); if ($mode -eq 'direct') { Restart-App } else { [Environment]::Exit(0) } } catch { $lblVer.Text = "v$AppVersion" } }
})
$win.Add_Closed({ $script:statusTimer.Stop(); if ($script:adminNotify) { $script:adminNotify.Visible = $false; $script:adminNotify.Dispose() } })
[void]$win.ShowDialog()
