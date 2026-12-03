# HMO Empfänger (WPF, Liquid Glass) - Pakete empfangen, installieren, Online-Status, Schnellhilfe
# Start: über BlipEmpfaenger.exe   (Argument "tray" = versteckt im Infobereich starten)
param([string]$BlipMode, [string]$BlipArg, [string]$BlipArg2, [string]$TestPaket, [string]$TestGames, [string]$TestZiel, [switch]$OhneAdmin)

# Update anwenden: wartet bis die alte Instanz beendet ist (Dateien entsperrt), kopiert, startet neu.
if ($BlipMode -eq 'applyupdate' -and $BlipArg -and (Test-Path -LiteralPath $BlipArg)) {
    if ($BlipArg2) { try { $op = Get-Process -Id ([int]$BlipArg2) -ErrorAction SilentlyContinue; if ($op) { [void]$op.WaitForExit(20000) } } catch {} }
    Start-Sleep -Milliseconds 400
    foreach ($src in @(Get-ChildItem -LiteralPath $BlipArg -File)) {
        $dst = Join-Path $PSScriptRoot $src.Name
        for ($i = 0; $i -lt 40; $i++) { try { Copy-Item -LiteralPath $src.FullName -Destination $dst -Force -ErrorAction Stop; break } catch { Start-Sleep -Milliseconds 300 } }
    }
    try { Remove-Item -LiteralPath $BlipArg -Recurse -Force -ErrorAction SilentlyContinue } catch {}
    try { $exe = Join-Path (Split-Path $PSScriptRoot) 'BlipEmpfaenger.exe'; if (Test-Path $exe) { Start-Process -FilePath $exe } } catch {}
    exit
}
$script:startTray = ($BlipMode -eq 'tray')

# Als Administrator neu starten (für Installation nach "Programme")
if (-not $TestPaket -and -not $OhneAdmin) {
    $principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $exe = Join-Path (Split-Path $PSScriptRoot) 'BlipEmpfaenger.exe'
        if (Test-Path $exe) { try { if ($script:startTray) { Start-Process -FilePath $exe -ArgumentList 'tray' -Verb RunAs } else { Start-Process -FilePath $exe -Verb RunAs }; return } catch { } }
    }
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
try { [void][Blip.Glass]::SetCurrentProcessExplicitAppUserModelID('HMO.Empfaenger') } catch {}

# ================================================================ Online: Updates
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$AppDir = $PSScriptRoot
$AppVersion = '0.0.0'
try { $AppVersion = (Get-Content (Join-Path $AppDir 'version.txt') -Raw -ErrorAction Stop).Trim() } catch { }
$UpdateUrl = ''
try { $UpdateUrl = [string](Get-Content (Join-Path $AppDir 'config.json') -Raw -ErrorAction Stop | ConvertFrom-Json).updateUrl } catch { }
function Test-NewerVersion([string]$a, [string]$b) { try { return ([version]$a) -gt ([version]$b) } catch { return $false } }
function Get-UpdateInfo { if (-not $UpdateUrl) { return $null }; try { $v = Invoke-RestMethod -Uri ($UpdateUrl + 'version.json?t=' + [DateTime]::UtcNow.Ticks) -TimeoutSec 8 -UseBasicParsing; if ($v.version -and (Test-NewerVersion ([string]$v.version) $AppVersion)) { return $v } } catch { }; $null }
function Install-AppUpdate($info, [string[]]$files) {
    $tmp = Join-Path $env:TEMP ('BlipUpdate_' + [guid]::NewGuid().ToString('N').Substring(0, 8)); New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    foreach ($f in $files) { $want = [string]$info.files.$f; if (-not $want) { continue }; $dst = Join-Path $tmp $f; Invoke-WebRequest -Uri ($UpdateUrl + 'app/' + $f + '?t=' + [DateTime]::UtcNow.Ticks) -OutFile $dst -UseBasicParsing -TimeoutSec 120; if ((Get-FileHash -LiteralPath $dst -Algorithm SHA256).Hash -ne $want.ToUpper()) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue; throw "Prüfsumme von $f stimmt nicht" } }
    [IO.File]::WriteAllText((Join-Path $tmp 'version.txt'), [string]$info.version)
    $exe = Get-ChildItem -LiteralPath (Split-Path $AppDir) -Filter 'Blip*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*Setup*' -and $_.Name -notlike '*uninstall*' } | Select-Object -First 1
    if ($exe) {
        # Helfer startet, wartet auf unser Ende (Dateien entsperrt), kopiert und startet neu. Bei Bedarf eleviert.
        Start-Process -FilePath $exe.FullName -ArgumentList 'applyupdate', $tmp, $PID -Verb RunAs
        return 'helper'
    }
    # Dev-Fallback (kein exe, z.B. aus dem Quellordner): direkt kopieren
    foreach ($f in @(Get-ChildItem -LiteralPath $tmp -File)) { Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $AppDir $f.Name) -Force }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    return 'direct'
}
function Restart-App { $exe = Get-ChildItem -LiteralPath (Split-Path $AppDir) -Filter 'Blip*.exe' -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*Setup*' } | Select-Object -First 1; if ($exe) { Start-Process -FilePath $exe.FullName -WorkingDirectory $exe.DirectoryName }; [Environment]::Exit(0) }
function Get-SafeKey([string]$s) { ($s -replace '[.#$\[\]/]', '_').Trim() }

# ================================================================ Daten
$cfgDir = Join-Path $env:APPDATA 'BlipEmpfaenger'; $cfgFile = Join-Path $cfgDir 'einstellungen.json'; $doneFile = Join-Path $cfgDir 'installiert.json'; $progFile = Join-Path $cfgDir 'programme.json'
New-Item -ItemType Directory -Force -Path $cfgDir | Out-Null
$defaultGames = 'C:\Games'; if (Test-Path 'D:\Games') { $defaultGames = 'D:\Games' }
$cfg = [pscustomobject]@{ Ordner = (Join-Path $env:USERPROFILE 'Downloads'); Games = $defaultGames; Loeschen = $false; Name = ''; Nick = ''; OnlineUrl = ''; OnlineKey = ''; Autostart = $false }
if (Test-Path $cfgFile) { try { $j = Get-Content $cfgFile -Raw | ConvertFrom-Json; if ($j.Ordner) { $cfg.Ordner = $j.Ordner }; if ($j.Games) { $cfg.Games = $j.Games }; if ($null -ne $j.Loeschen) { $cfg.Loeschen = [bool]$j.Loeschen }; if ($null -ne $j.Autostart) { $cfg.Autostart = [bool]$j.Autostart }; foreach ($k in 'Name', 'Nick', 'OnlineUrl', 'OnlineKey') { if ($j.$k) { $cfg.$k = [string]$j.$k } } } catch {} }
if ($TestGames) { $cfg.Games = $TestGames }
function Save-Config { $cfg | ConvertTo-Json | Set-Content $cfgFile -Encoding UTF8 }

$installed = @{}
if (Test-Path $doneFile) { try { $dkeys = Get-Content $doneFile -Raw | ConvertFrom-Json; foreach ($k in @($dkeys)) { if ($k) { $installed[[string]$k] = $true } } } catch {} }
function Save-Done { ConvertTo-Json -InputObject @($installed.Keys) | Set-Content $doneFile -Encoding UTF8 }
$programs = New-Object System.Collections.ArrayList
if (Test-Path $progFile) { try { $plist = Get-Content $progFile -Raw | ConvertFrom-Json; foreach ($x in @($plist)) { if ($x) { [void]$programs.Add([string]$x) } } } catch {} }
function Add-Program([string]$n) { if ($n -and -not $programs.Contains($n)) { [void]$programs.Add($n); ConvertTo-Json -InputObject @($programs) | Set-Content $progFile -Encoding UTF8 } }

# ---------------------------------------------------------------- Online-Status (Firebase)
$script:stateText = 'bereit'; $script:helpRequest = 0
function Get-DisplayName { if ($cfg.Nick) { $cfg.Nick } elseif ($cfg.Name) { $cfg.Name } else { $env:USERNAME } }
function Send-Status([string]$state) {
    if (-not $cfg.OnlineUrl -or -not $cfg.OnlineKey -or -not $cfg.Name) { return $false }
    $body = [ordered]@{ name = $cfg.Name; nick = (Get-DisplayName); version = $AppVersion; online = ($state -ne 'offline'); state = $state; seen = @{ '.sv' = 'timestamp' }; installed = @($programs); helpRequest = $script:helpRequest; admin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
    $json = ConvertTo-Json -InputObject $body -Depth 4 -Compress
    $uri = "$($cfg.OnlineUrl.TrimEnd('/'))/$($cfg.OnlineKey)/status/$(Get-SafeKey $cfg.Name).json"
    try { Invoke-RestMethod -Method Put -Uri $uri -Body ([Text.Encoding]::UTF8.GetBytes($json)) -ContentType 'application/json; charset=utf-8' -TimeoutSec 5 | Out-Null; return $true } catch { return $false }
}
function Update-OnlineFromManifest($m) {
    $changed = $false
    if ($m.online -and $m.online.url -and $m.online.key -and ($cfg.OnlineKey -ne [string]$m.online.key -or $cfg.OnlineUrl -ne [string]$m.online.url)) { $cfg.OnlineUrl = [string]$m.online.url; $cfg.OnlineKey = [string]$m.online.key; $changed = $true }
    if (-not $cfg.Name -and $m.fuer) { $cfg.Name = [string]$m.fuer; $changed = $true }
    if ($changed) { Save-Config }; $changed
}
# IT-Hilfe: der Admin legt den Schnellhilfe-Code unter codes/<name> ab, der Empfänger holt ihn
function Get-CodeUri { "$($cfg.OnlineUrl.TrimEnd('/'))/$($cfg.OnlineKey)/codes/$(Get-SafeKey $cfg.Name).json" }
function Clear-AdminCode { try { Invoke-RestMethod -Method Delete -Uri (Get-CodeUri) -TimeoutSec 5 | Out-Null } catch {} }
function Get-AdminCode { try { $r = Invoke-RestMethod -Uri (Get-CodeUri) -TimeoutSec 5 -UseBasicParsing; if ($r -and $r.code) { return [string]$r.code } } catch {}; '' }

# Eigener Glas-Dialog (statt der grauen Windows-Box). Mit optionalem Code + Kopieren-Button.
function Show-ItDialog([string]$title, [string]$message, [string]$code) {
    $dx = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  WindowStyle="None" AllowsTransparency="True" Background="Transparent" SizeToContent="WidthAndHeight" ResizeMode="NoResize"
  WindowStartupLocation="CenterOwner" ShowInTaskbar="False" FontFamily="Segoe UI" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="DBtn" TargetType="Button">
      <Setter Property="Foreground" Value="White"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Height" Value="36"/><Setter Property="Padding" Value="18,0"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="Button">
        <Border x:Name="bb" CornerRadius="10" Padding="{TemplateBinding Padding}" BorderThickness="1" BorderBrush="#66CBA6FF">
          <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#777C3AED" Offset="0"/><GradientStop Color="#77C026D3" Offset="1"/></LinearGradientBrush></Border.Background>
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
        <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bb" Property="Opacity" Value="0.82"/></Trigger></ControlTemplate.Triggers>
      </ControlTemplate></Setter.Value></Setter></Style>
  </Window.Resources>
  <Border CornerRadius="18" BorderThickness="1" BorderBrush="#66CBA6FF" Padding="24" Width="430">
    <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#F52B1450" Offset="0"/><GradientStop Color="#F5180A33" Offset="1"/></LinearGradientBrush></Border.Background>
    <StackPanel>
      <TextBlock x:Name="d_title" FontSize="18" FontWeight="SemiBold" Foreground="White"/>
      <TextBlock x:Name="d_msg" TextWrapping="Wrap" Margin="0,10,0,0" Foreground="#E8DFFA" FontSize="13.5"/>
      <Border x:Name="d_codebox" Visibility="Collapsed" Margin="0,14,0,0" CornerRadius="12" Background="#55160A2E" BorderBrush="#66CBA6FF" BorderThickness="1" Padding="16,10">
        <Grid><Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <TextBlock x:Name="d_code" FontSize="28" FontWeight="Bold" FontFamily="Consolas" Foreground="White" VerticalAlignment="Center"/>
          <Button x:Name="d_copy" Grid.Column="1" Style="{StaticResource DBtn}" Content="Kopieren"/>
        </Grid></Border>
      <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,20,0,0">
        <Button x:Name="d_ok" Style="{StaticResource DBtn}" Content="OK" MinWidth="100"/>
      </StackPanel>
    </StackPanel>
  </Border>
</Window>
"@
    $d = [Windows.Markup.XamlReader]::Parse($dx)
    try { $d.Owner = $win } catch {}
    $d.FindName('d_title').Text = $title; $d.FindName('d_msg').Text = $message
    if ($code) {
        $d.FindName('d_codebox').Visibility = 'Visible'; $d.FindName('d_code').Text = $code
        $cp = $d.FindName('d_copy'); $cp.Tag = $code
        $cp.Add_Click({ param($s, $e) try { [System.Windows.Forms.Clipboard]::SetText([string]$s.Tag) } catch {}; $s.Content = 'Kopiert!' })
    }
    $d.FindName('d_ok').Add_Click({ $d.Close() })
    $d.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Escape' -or $e.Key -eq 'Return') { $d.Close() } })
    [void]$d.ShowDialog()
}

# ---------------------------------------------------------------- Autostart (geplante Aufgabe, läuft ohne UAC beim Anmelden)
$taskName = 'HMO Empfaenger Autostart'
function Set-Autostart([bool]$on) {
    $exe = Join-Path (Split-Path $AppDir) 'BlipEmpfaenger.exe'
    if (-not (Test-Path $exe)) { return $false }
    try {
        if ($on) {
            $a = New-ScheduledTaskAction -Execute $exe -Argument 'tray'
            $t = New-ScheduledTaskTrigger -AtLogOn -User ([Security.Principal.WindowsIdentity]::GetCurrent().Name)
            $set = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero)
            $pr = New-ScheduledTaskPrincipal -UserId ([Security.Principal.WindowsIdentity]::GetCurrent().Name) -RunLevel Highest -LogonType Interactive
            Register-ScheduledTask -TaskName $taskName -Action $a -Trigger $t -Settings $set -Principal $pr -Force -ErrorAction Stop | Out-Null
        } else { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue }
        return $true
    } catch { return $false }
}
function Test-Autostart { try { [bool](Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) } catch { $false } }

# ---------------------------------------------------------------- Windows-Schnellhilfe
function Start-QuickAssist {
    try { Start-Process 'quickassist.exe' -ErrorAction Stop; return $true } catch {}
    try { Start-Process 'explorer.exe' 'shell:AppsFolder\MicrosoftCorporationII.QuickAssist_8wekyb3d8bbwe!App' -ErrorAction Stop; return $true } catch {}
    try { Start-Process 'ms-quick-assist:' -ErrorAction Stop; return $true } catch {}
    $false
}

# ================================================================ Anzeige-Helfer (für die Installationslogik)
$script:logBox = $null; $script:prog = $null; $script:progLabel = $null
# WPF-"DoEvents": zeichnet Oberflaeche + Animationen, waehrend der UI-Thread (z.B. beim Entpacken) blockiert ist
function Invoke-UiEvents {
    if (-not $script:prog) { return }
    try {
        $frame = New-Object System.Windows.Threading.DispatcherFrame
        $null = [System.Windows.Threading.Dispatcher]::CurrentDispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [System.Windows.Threading.DispatcherOperationCallback] { param($f) $f.Continue = $false; $null }, $frame)
        [System.Windows.Threading.Dispatcher]::PushFrame($frame)
    } catch {}
}
function Write-Log($tv) { if ($script:logBox) { $script:logBox.AppendText("$tv`r`n"); $script:logBox.ScrollToEnd(); Invoke-UiEvents } else { Write-Host $tv } }
function Set-Progress($value, [string]$text) {
    if (-not $script:prog) { return }
    if ($null -eq $value) { $script:prog.Visibility = 'Collapsed'; if ($script:progLabel) { $script:progLabel.Text = '' } }
    elseif ($value -lt 0) { $script:prog.IsIndeterminate = $true; $script:prog.Visibility = 'Visible' }
    else { $script:prog.IsIndeterminate = $false; $script:prog.Value = [math]::Min(100, [math]::Max(0, [double]$value)); $script:prog.Visibility = 'Visible' }
    if ($script:progLabel) { $script:progLabel.Text = $text }
    Invoke-UiEvents
    [System.Windows.Forms.Application]::DoEvents()
}
function Format-Size([double]$b) { if ($b -ge 1GB) { '{0:N1} GB' -f ($b / 1GB) } elseif ($b -ge 1MB) { '{0:N0} MB' -f ($b / 1MB) } else { '{0:N0} KB' -f ($b / 1KB) } }
function Resolve-Placeholders([string]$s) {
    if (-not $s) { return '' }
    $map = [ordered]@{ '{Games}' = $cfg.Games; '{ProgramFilesX86}' = ${env:ProgramFiles(x86)}; '{ProgramFiles}' = $env:ProgramFiles; '{LocalAppData}' = $env:LOCALAPPDATA; '{AppData}' = $env:APPDATA; '{Desktop}' = [Environment]::GetFolderPath('Desktop'); '{Documents}' = [Environment]::GetFolderPath('MyDocuments'); '{UserProfile}' = $env:USERPROFILE }
    foreach ($k in $map.Keys) { $s = $s -ireplace [regex]::Escape($k), ([string]$map[$k] -replace '\$', '$$$$') }
    [Environment]::ExpandEnvironmentVariables($s).TrimEnd('\')
}
function Invoke-Wait($file, [string]$arguments, [bool]$hidden, [string]$what) {
    $sp = @{ FilePath = $file; PassThru = $true }; if ($arguments) { $sp.ArgumentList = $arguments }; if ($hidden) { $sp.WindowStyle = 'Hidden' }
    $p = Start-Process @sp; $null = $p.Handle; $start = [DateTime]::Now
    while (-not $p.HasExited) { if ($what) { Set-Progress -1 ("$what  " + ([DateTime]::Now - $start).ToString('mm\:ss')) } else { Invoke-UiEvents }; [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 120 }
    $p.ExitCode
}
function Get-HashWithProgress($path) {
    $sha = [Security.Cryptography.SHA256]::Create(); $fs = [IO.File]::OpenRead($path); $buf = New-Object byte[] (8MB); $total = [math]::Max([long]1, [long]$fs.Length); $done = 0; $last = [DateTime]::Now
    try { while (($n = $fs.Read($buf, 0, $buf.Length)) -gt 0) { [void]$sha.TransformBlock($buf, 0, $n, $null, 0); $done += $n; if (([DateTime]::Now - $last).TotalMilliseconds -gt 250) { $pct = [int](100 * $done / $total); Set-Progress $pct "Prüfe Datei... $pct %"; $last = [DateTime]::Now } }; [void]$sha.TransformFinalBlock($buf, 0, 0); ([BitConverter]::ToString($sha.Hash) -replace '-', '') } finally { $fs.Dispose(); $sha.Dispose() }
}

# ================================================================ Paket/Install-Logik (unverändert portiert)
function Read-Manifest($zipPath) {
    try { $z = [IO.Compression.ZipFile]::OpenRead($zipPath); try { $e = $z.GetEntry('blip-paket.json'); if (-not $e) { return $null }; $sr = New-Object IO.StreamReader($e.Open(), [Text.Encoding]::UTF8); $tv = $sr.ReadToEnd(); $sr.Close(); $m = $tv | ConvertFrom-Json; $inside = [bool]($m.archiv -and $z.GetEntry([string]$m.archiv)); $m | Add-Member -NotePropertyName _imPaket -NotePropertyValue $inside -Force; return $m } finally { $z.Dispose() } } catch { return $null }
}
function Find-Archive($pkgPath, $m) {
    if ($m._imPaket) { return @{ Path = $null; Ready = $true; Status = '' } }
    $dir = Split-Path $pkgPath; $want = [long]$m.groesse; $p = Join-Path $dir ([string]$m.archiv)
    if (-not (Test-Path -LiteralPath $p)) { $ext = [IO.Path]::GetExtension([string]$m.archiv); $c = Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -eq $ext -and $_.Length -eq $want } | Select-Object -First 1; if ($c) { $p = $c.FullName } else { return @{ Path = $null; Ready = $false; Status = "warte auf $($m.archiv)" } } }
    $len = (Get-Item -LiteralPath $p).Length
    if ($want -gt 0 -and $len -lt $want) { return @{ Path = $p; Ready = $false; Status = ('empfange... {0:N0} %' -f (100 * $len / $want)) } }
    @{ Path = $p; Ready = $true; Status = '' }
}
function Expand-BlipArchive($archive, $dest, [string]$pw, $bundledUnrar) {
    New-Item -ItemType Directory -Force -Path $dest | Out-Null; $ext = [IO.Path]::GetExtension($archive).ToLower(); $what = 'Entpacke...'
    if ($ext -eq '.zip' -and -not $pw) { $rc = Invoke-Wait (Join-Path $env:SystemRoot 'System32\tar.exe') "-xf `"$archive`" -C `"$dest`"" $true $what; if ($rc -eq 0) { return $true }; try { [IO.Compression.ZipFile]::ExtractToDirectory($archive, $dest); return $true } catch { Write-Log "  ZIP-Fehler: $($_.Exception.Message)" } }
    $pwArg = '-p-'; if ($pw) { $pwArg = "-p$pw" }; $pwArg = '"' + ($pwArg -replace '"', '\"') + '"'
    if ($ext -eq '.rar') {
        $unrars = @($bundledUnrar, "$env:ProgramFiles\WinRAR\UnRAR.exe", "${env:ProgramFiles(x86)}\WinRAR\UnRAR.exe") | Where-Object { $_ -and (Test-Path $_) }
        foreach ($u in $unrars) { $rc = Invoke-Wait $u "x -y -c- $pwArg `"$archive`" `"$dest\\`"" $true $what; if ($rc -eq 0) { return $true }; if ($rc -eq 11 -or $rc -eq 3) { Write-Log '  Passwort falsch oder Archiv beschädigt!'; return $false }; if ($rc -eq 5) { Write-Log '  Fehler beim Schreiben - Festplatte voll?'; return $false }; Write-Log "  UnRAR-Fehler (Code $rc)" }
    }
    $7z = @("$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe") | Where-Object { $_ -and (Test-Path $_) } | Select-Object -First 1
    if ($7z -and (Invoke-Wait $7z "x -y $pwArg `"-o$dest`" `"$archive`"" $true $what) -eq 0) { return $true }
    $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
    if ($ext -ne '.zip' -and (Test-Path $tar)) { $tArgs = "-xf `"$archive`" -C `"$dest`""; if ($pw) { $tArgs = "--passphrase `"$($pw -replace '"', '\"')`" " + $tArgs }; if ((Invoke-Wait $tar $tArgs $true $what) -eq 0) { return $true } }
    $false
}
$uninstRoots = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
function Get-UninstallKeys { foreach ($r in $uninstRoots) { Get-ChildItem $r -ErrorAction SilentlyContinue | ForEach-Object { $_.PSPath } } }
function Find-NewInstallDir($before) { foreach ($k in @(Get-UninstallKeys | Where-Object { $before -notcontains $_ })) { $p = Get-ItemProperty $k -ErrorAction SilentlyContinue; if ($p.InstallLocation -and (Test-Path $p.InstallLocation)) { return $p.InstallLocation.Trim('"').TrimEnd('\') }; if ($p.DisplayIcon) { $ic = ($p.DisplayIcon -split ',')[0].Trim('"'); if (Test-Path $ic) { return (Split-Path $ic) } } }; '' }
function Move-Merge($srcItem, $dstDir, [bool]$keep) {
    $target = Join-Path $dstDir (Split-Path $srcItem -Leaf); $sameDrive = [IO.Path]::GetPathRoot($srcItem) -eq [IO.Path]::GetPathRoot($dstDir)
    if (Test-Path -LiteralPath $srcItem -PathType Container) { if (-not $keep -and $sameDrive -and -not (Test-Path -LiteralPath $target)) { Move-Item -LiteralPath $srcItem -Destination $target; return }; $mv = ''; if (-not $keep) { $mv = ' /MOVE' }; $rc = Invoke-Wait 'robocopy.exe' "`"$srcItem`" `"$target`" /E /IS /IT$mv /R:1 /W:1 /NFL /NDL /NJH /NJS /NP" $true 'Kopiere Dateien...'; if ($rc -ge 8) { throw "Kopieren fehlgeschlagen: $srcItem" } }
    else { if (Test-Path -LiteralPath $target) { Remove-Item -LiteralPath $target -Force }; if ($keep) { Copy-Item -LiteralPath $srcItem -Destination $target } else { Move-Item -LiteralPath $srcItem -Destination $target } }
}
function Get-RuleSource($rule) { $src = ([string]$rule.quelle -replace '/', '\').Trim('\'); $co = $false; if ($src -eq '*') { $co = $true; $src = '' } elseif ($src.EndsWith('\*')) { $co = $true; $src = $src.Substring(0, $src.Length - 2) }; @{ Src = $src; ContentsOnly = $co } }
function Invoke-MoveRule($rule, $root, $instDir, [bool]$keep) {
    $s = Get-RuleSource $rule; $rootFull = [IO.Path]::GetFullPath($root); $srcFull = $rootFull; if ($s.Src) { $srcFull = [IO.Path]::GetFullPath((Join-Path $rootFull $s.Src)) }
    if (-not $srcFull.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) { throw "Ungültiger Pfad im Paket: $($rule.quelle)" }
    if (-not (Test-Path -LiteralPath $srcFull)) { Write-Log "  ! nicht im Archiv gefunden: $($rule.quelle)"; return }
    $tv = Resolve-Placeholders ([string]$rule.ziel); if (-not $tv) { $dst = $instDir } elseif ([IO.Path]::IsPathRooted($tv)) { $dst = $tv } else { $dst = Join-Path $instDir $tv }
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    if ($s.ContentsOnly) { foreach ($c in @(Get-ChildItem -LiteralPath $srcFull -Force)) { Move-Merge $c.FullName $dst $keep } } else { Move-Merge $srcFull $dst $keep }
    Write-Log "  OK  $($rule.quelle)  ->  $dst"
}
function Test-Portable($m) { @('portable', 'none') -contains [string]$m.installerTyp }
function Test-CanChangeDir($m) { (Test-Portable $m) -or (@('inno', 'nsis', 'msi') -contains [string]$m.installerTyp) }
function Get-TargetDir($m, [string]$override) { if ($override -and (Test-CanChangeDir $m)) { return $override.TrimEnd('\') }; Resolve-Placeholders ([string]$m.installOrdner) }
function Get-PlanText($m, [string]$override) {
    $l = New-Object System.Collections.Generic.List[string]; $l.Add("Paket:  $($m.name)"); $l.Add("Von:    $($m.von)        Für: $($m.fuer)        Erstellt: $($m.erstellt)"); $l.Add(''); $n = 1
    $sz = ''; if ($m.groesse) { $sz = " ($(Format-Size $m.groesse))" }; $l.Add("$n. '$($m.archiv)'$sz entpacken"); $n++
    $d = Get-TargetDir $m $override; if (-not $d) { $d = '(wird nach der Installation erkannt)' }
    if (Test-Portable $m) { $l.Add("$n. Programm nach $d legen (portable)"); $n++ } else { if ($m.installer) { $l.Add("$n. '$($m.installer)' automatisch installieren"); $n++ }; $l.Add("     Installationsordner: $d") }
    foreach ($r in @($m.verschieben)) { if (-not $r) { continue }; $z = 'Programmordner'; if ($r.ziel) { $z = $r.ziel }; $l.Add("$n. '$($r.quelle)'  ->  $z"); $n++ }
    if ($m.verknuepfung -and $m.verknuepfung.exe) { $vn = $m.verknuepfung.name; if (-not $vn) { $vn = [IO.Path]::GetFileNameWithoutExtension($m.verknuepfung.exe) }; $l.Add("$n. Desktop-Verknüpfung '$vn' anlegen") }
    $l -join "`r`n"
}
function Install-BlipPackage($pkgPath, $m, [bool]$interactive, [string]$override) {
    $portable = Test-Portable $m; $instDir = Get-TargetDir $m $override; $forceDir = [bool]($override -and (Test-CanChangeDir $m)); $started = [DateTime]::Now
    $workBase = $env:TEMP
    if ($portable) { if (-not $instDir) { Write-Log 'FEHLER: Paket hat keinen Zielordner.'; return $false }; $parent = Split-Path $instDir -Parent; New-Item -ItemType Directory -Force -Path $parent | Out-Null; $workBase = $parent }
    $work = Join-Path $workBase ('_BlipTemp_' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    try {
        New-Item -ItemType Directory -Force -Path $work | Out-Null
        Write-Log "1. Prüfe '$($m.archiv)'..."; $bundled = $null
        $z = [IO.Compression.ZipFile]::OpenRead($pkgPath)
        try { if ($m._imPaket) { $archPath = Join-Path $work ([IO.Path]::GetFileName([string]$m.archiv)); [IO.Compression.ZipFileExtensions]::ExtractToFile($z.GetEntry([string]$m.archiv), $archPath, $true) }; if ($m.entpacker) { $te = $z.GetEntry([string]$m.entpacker); if ($te) { $bundled = Join-Path $work 'UnRAR.exe'; [IO.Compression.ZipFileExtensions]::ExtractToFile($te, $bundled, $true) } } } finally { $z.Dispose() }
        if (-not $m._imPaket) { $fa = Find-Archive $pkgPath $m; if (-not $fa.Ready) { throw "Das Archiv ist noch nicht vollständig da ($($fa.Status))." }; $archPath = $fa.Path }
        $archSize = (Get-Item -LiteralPath $archPath).Length
        if ($m.sha256) { $h = Get-HashWithProgress $archPath; if ($h -ne $m.sha256) { throw 'Prüfsumme stimmt nicht - Archiv beschädigt/unvollständig.' }; Write-Log '  Prüfsumme OK' }
        $drive = New-Object IO.DriveInfo ([IO.Path]::GetPathRoot($work)); $need = [long]($archSize * 1.2)
        if ($drive.AvailableFreeSpace -lt $need) { $msg = "Auf Laufwerk $($drive.Name) sind nur $(Format-Size $drive.AvailableFreeSpace) frei, benötigt ca. $(Format-Size $need)."; if (-not $interactive) { throw $msg }; if ([System.Windows.Forms.MessageBox]::Show("$msg`n`nTrotzdem versuchen?", 'Speicherplatz', 'YesNo', 'Warning') -ne 'Yes') { throw 'Abgebrochen: zu wenig Speicherplatz.' } }
        Write-Log "  Entpacke $(Format-Size $archSize)..."; $content = Join-Path $work 'inhalt'
        if (-not (Expand-BlipArchive $archPath $content ([string]$m.passwort) $bundled)) { throw 'Archiv konnte nicht entpackt werden (Passwort falsch, Festplatte voll oder kein Entpacker).' }
        Write-Log "  Entpackt in $(([DateTime]::Now - $started).ToString('mm\:ss')) min"
        $rules = @($m.verschieben | Where-Object { $_ }); $ruleRoot = $content
        if ($portable) {
            $stage = Join-Path $work 'regeln'
            foreach ($r in $rules) { $s = Get-RuleSource $r; if (-not $s.Src) { continue }; $from = Join-Path $content $s.Src; $to = Join-Path $stage $s.Src; if ((Test-Path -LiteralPath $from) -and -not (Test-Path -LiteralPath $to)) { New-Item -ItemType Directory -Force -Path (Split-Path $to) | Out-Null; Move-Item -LiteralPath $from -Destination $to; $par = Split-Path $from; while ($par.Length -gt $content.Length -and -not (Get-ChildItem -LiteralPath $par -Force)) { Remove-Item -LiteralPath $par -Force; $par = Split-Path $par } } }
            if ($rules.Count -gt 0) { $ruleRoot = $stage }
            $mainRoot = $content; $top = @(Get-ChildItem -LiteralPath $content -Force); if ($top.Count -eq 1 -and $top[0].PSIsContainer) { $mainRoot = $top[0].FullName }
            Write-Log "2. Lege Programm nach $instDir..."
            if (-not (Test-Path -LiteralPath $instDir) -and [IO.Path]::GetPathRoot($mainRoot) -eq [IO.Path]::GetPathRoot($instDir)) { Move-Item -LiteralPath $mainRoot -Destination $instDir } else { New-Item -ItemType Directory -Force -Path $instDir | Out-Null; foreach ($c in @(Get-ChildItem -LiteralPath $mainRoot -Force)) { Move-Merge $c.FullName $instDir $false } }
        } elseif ($m.installer) {
            $setup = Join-Path $content (([string]$m.installer) -replace '/', '\'); if (-not (Test-Path -LiteralPath $setup)) { throw "Installer nicht gefunden: $($m.installer)" }
            $argLine = [string]$m.parameter
            if (($m.ordnerUebergeben -or $forceDir) -and $instDir) { switch ($m.installerTyp) { 'inno' { $argLine += " /DIR=`"$instDir`"" } 'nsis' { $argLine += " /D=$instDir" } 'msi' { $argLine += " INSTALLDIR=`"$instDir`"" } } }
            Write-Log "2. Installiere '$($m.installer)'..."; $before = @(Get-UninstallKeys)
            if ($setup.ToLower().EndsWith('.msi')) { $rc = Invoke-Wait 'msiexec.exe' "/i `"$setup`" $argLine" $false 'Installiere...' } else { $rc = Invoke-Wait $setup $argLine $false 'Installiere...' }
            Write-Log "  Installer beendet (Code $rc)"
            if ($rc -ne 0 -and $rc -ne 3010) { if (-not $interactive) { throw "Installer meldet Fehlercode $rc" }; if ([System.Windows.Forms.MessageBox]::Show("Der Installer hat Code $rc gemeldet. Trotzdem weitermachen?", 'Installer', 'YesNo', 'Warning') -ne 'Yes') { throw "Abgebrochen (Installer-Code $rc)" } }
            if (-not $instDir) { $instDir = Find-NewInstallDir $before; if ($instDir) { Write-Log "  Installationsordner erkannt: $instDir" } }
        }
        if (-not $instDir -or -not (Test-Path -LiteralPath $instDir)) { if ($interactive) { $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = "Installationsordner von '$($m.name)' bitte auswählen:"; if ($d.ShowDialog() -ne 'OK') { throw 'Kein Installationsordner gewählt.' }; $instDir = $d.SelectedPath } else { throw 'Installationsordner unbekannt.' } }
        if ($rules.Count -gt 0) { Write-Log '3. Verschiebe Dateien...'; for ($i = 0; $i -lt $rules.Count; $i++) { $src = (Get-RuleSource $rules[$i]).Src; $usedLater = @($rules[($i + 1)..($rules.Count)] | Where-Object { $_ -and (Get-RuleSource $_).Src -eq $src }).Count -gt 0; if ($i -eq $rules.Count - 1) { $usedLater = $false }; Invoke-MoveRule $rules[$i] $ruleRoot $instDir $usedLater } }
        if ($m.verknuepfung -and $m.verknuepfung.exe) {
            Write-Log '4. Lege Desktop-Verknüpfung an...'; $rel = ([string]$m.verknuepfung.exe -replace '/', '\').Trim('\'); $cands = @((Join-Path $instDir $rel)); if ($rel.Contains('\')) { $cands += (Join-Path $instDir ($rel.Substring($rel.IndexOf('\') + 1))) }
            $exe = $cands | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1; if (-not $exe) { $f = Get-ChildItem -LiteralPath $instDir -Recurse -Filter (Split-Path $rel -Leaf) -ErrorAction SilentlyContinue | Select-Object -First 1; if ($f) { $exe = $f.FullName } }
            if ($exe) { $vn = [string]$m.verknuepfung.name; if (-not $vn) { $vn = [IO.Path]::GetFileNameWithoutExtension($exe) }; $vn = $vn -replace '[\\/:*?"<>|]', '_'; $lnk = Join-Path ([Environment]::GetFolderPath('Desktop')) "$vn.lnk"; $sc = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk); $sc.TargetPath = $exe; $sc.WorkingDirectory = Split-Path $exe; $sc.IconLocation = "$exe,0"; $sc.Save(); Write-Log "  OK  $lnk" } else { Write-Log "  ! Exe nicht gefunden: $($m.verknuepfung.exe)" }
        }
        Write-Log "FERTIG: '$($m.name)' liegt in $instDir  (Dauer $(([DateTime]::Now - $started).ToString('mm\:ss')) min)"; $script:lastArchive = $archPath; return $true
    } catch { Write-Log "FEHLER: $($_.Exception.Message)"; return $false } finally { Set-Progress -1 'Räume auf...'; Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue; Set-Progress $null }
}

# Testmodus (ohne Fenster)
if ($TestPaket) { $m = Read-Manifest $TestPaket; if (-not $m) { Write-Host 'Kein gültiges Blip-Paket.'; exit 2 }; Write-Host (Get-PlanText $m $TestZiel); Write-Host ''; if (Install-BlipPackage $TestPaket $m $false $TestZiel) { exit 0 } else { exit 1 } }

# ================================================================ Oberfläche (XAML)
$logoPath = Join-Path $AppDir 'logo.png'
if (-not (Test-Path $logoPath)) { $cacheDir = Join-Path $env:LOCALAPPDATA 'BlipTools'; $cp = Join-Path $cacheDir 'logo.png'; if (Test-Path $cp) { $logoPath = $cp } elseif ($UpdateUrl) { try { New-Item -ItemType Directory -Force -Path $cacheDir | Out-Null; Invoke-WebRequest -Uri ($UpdateUrl + 'app/logo.png') -OutFile $cp -UseBasicParsing -TimeoutSec 20; $logoPath = $cp } catch {} } }
$logoXaml = ''; if (Test-Path $logoPath) { $logoXaml = "<Border.Background><ImageBrush ImageSource=`"$($logoPath.Replace('\','/'))`" Stretch=`"UniformToFill`"/></Border.Background>" }
$isAdmin = (New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$xamlStr = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
  Title="HMO Empfänger" Width="1040" Height="820" MinWidth="900" MinHeight="680" Background="Transparent"
  WindowStartupLocation="CenterScreen" TextOptions.TextFormattingMode="Display" FontFamily="Segoe UI" Foreground="White">
  <Window.Resources>
    <SolidColorBrush x:Key="Muted" Color="#CBBEEA"/>
    <Style TargetType="TextBlock"><Setter Property="Foreground" Value="White"/></Style>
    <Style x:Key="Cap" TargetType="TextBlock"><Setter Property="Foreground" Value="{StaticResource Muted}"/><Setter Property="FontSize" Value="11.5"/><Setter Property="FontWeight" Value="Bold"/></Style>
    <Style x:Key="Card" TargetType="Border">
      <Setter Property="CornerRadius" Value="18"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="16"/>
      <Setter Property="Background"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#662E1452" Offset="0"/><GradientStop Color="#66190A34" Offset="1"/></LinearGradientBrush></Setter.Value></Setter>
      <Setter Property="BorderBrush"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#80CBA6FF" Offset="0"/><GradientStop Color="#20CBA6FF" Offset="1"/></LinearGradientBrush></Setter.Value></Setter>
    </Style>
    <Style x:Key="Glass" TargetType="Button">
      <Setter Property="Foreground" Value="White"/><Setter Property="FontWeight" Value="SemiBold"/><Setter Property="Cursor" Value="Hand"/><Setter Property="Height" Value="38"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Grid x:Name="r" RenderTransformOrigin="0.5,0.5"><Grid.RenderTransform><ScaleTransform/></Grid.RenderTransform>
            <Border x:Name="b" CornerRadius="12" BorderThickness="1" Padding="16,0">
              <Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#3AFFFFFF" Offset="0"/><GradientStop Color="#10FFFFFF" Offset="1"/></LinearGradientBrush></Border.Background>
              <Border.BorderBrush><LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#90FFFFFF" Offset="0"/><GradientStop Color="#20FFFFFF" Offset="1"/></LinearGradientBrush></Border.BorderBrush>
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border></Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True">
              <Trigger.EnterActions><BeginStoryboard><Storyboard>
                <DoubleAnimation Storyboard.TargetName="r" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" To="1.06" Duration="0:0:0.18"><DoubleAnimation.EasingFunction><BackEase Amplitude="0.6" EasingMode="EaseOut"/></DoubleAnimation.EasingFunction></DoubleAnimation>
                <DoubleAnimation Storyboard.TargetName="r" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" To="1.06" Duration="0:0:0.18"><DoubleAnimation.EasingFunction><BackEase Amplitude="0.6" EasingMode="EaseOut"/></DoubleAnimation.EasingFunction></DoubleAnimation>
              </Storyboard></BeginStoryboard></Trigger.EnterActions>
              <Trigger.ExitActions><BeginStoryboard><Storyboard>
                <DoubleAnimation Storyboard.TargetName="r" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleX)" To="1" Duration="0:0:0.2"/>
                <DoubleAnimation Storyboard.TargetName="r" Storyboard.TargetProperty="(UIElement.RenderTransform).(ScaleTransform.ScaleY)" To="1" Duration="0:0:0.2"/>
              </Storyboard></BeginStoryboard></Trigger.ExitActions></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
          </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
    <!-- Umschalter -->
    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Foreground" Value="White"/>
      <Setter Property="Template"><Setter.Value><ControlTemplate TargetType="CheckBox">
        <StackPanel Orientation="Horizontal">
          <Border x:Name="tr" Width="44" Height="24" CornerRadius="12" Background="#33000000" BorderBrush="#40FFFFFF" BorderThickness="1">
            <Ellipse x:Name="kn" Width="18" Height="18" Fill="White" HorizontalAlignment="Left" Margin="3,0,0,0"/></Border>
          <ContentPresenter VerticalAlignment="Center" Margin="10,0,0,0"/></StackPanel>
        <ControlTemplate.Triggers>
          <Trigger Property="IsChecked" Value="True"><Setter TargetName="kn" Property="HorizontalAlignment" Value="Right"/><Setter TargetName="kn" Property="Margin" Value="0,0,3,0"/>
            <Setter TargetName="tr" Property="Background"><Setter.Value><LinearGradientBrush StartPoint="0,0" EndPoint="1,0"><GradientStop Color="#5C7CFA" Offset="0"/><GradientStop Color="#A855F7" Offset="1"/></LinearGradientBrush></Setter.Value></Setter></Trigger>
        </ControlTemplate.Triggers></ControlTemplate></Setter.Value></Setter></Style>
    <Style TargetType="TextBox"><Setter Property="Background" Value="#55160A2E"/><Setter Property="Foreground" Value="White"/><Setter Property="BorderBrush" Value="#55CBA6FF"/><Setter Property="BorderThickness" Value="1"/><Setter Property="Padding" Value="6,4"/><Setter Property="Height" Value="30"/><Setter Property="CaretBrush" Value="White"/></Style>
  </Window.Resources>

  <Grid>
    <!-- Lila Verlauf über dem Acrylic -->
    <Border><Border.Background><LinearGradientBrush StartPoint="0,0" EndPoint="1,1"><GradientStop Color="#574B1D95" Offset="0"/><GradientStop Color="#57431276" Offset="0.5"/><GradientStop Color="#579A2BC0" Offset="1"/></LinearGradientBrush></Border.Background></Border>
    <Grid Margin="16">
      <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>

      <Border Grid.Row="0" Style="{StaticResource Card}" Padding="14" Margin="0,0,0,12">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <Border x:Name="logoBox" Width="52" Height="52" CornerRadius="13" BorderThickness="1" BorderBrush="#60FFFFFF" Cursor="Hand">$logoXaml</Border>
          <StackPanel Grid.Column="1" VerticalAlignment="Center" Margin="14,0,0,0">
            <TextBlock Text="HMO Empfänger" FontSize="22" FontWeight="SemiBold"/>
            <TextBlock Text="Pakete von deinen Freunden automatisch installieren" Foreground="{StaticResource Muted}" FontSize="12"/>
          </StackPanel>
          <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
            <Border CornerRadius="9" Background="#44241046" Padding="10,6" Margin="0,0,8,0"><TextBlock x:Name="lblOnline" Text="..." Foreground="{StaticResource Muted}" FontWeight="SemiBold"/></Border>
            <Border CornerRadius="9" Background="#44241046" Padding="10,6" Margin="0,0,8,0"><TextBlock x:Name="lblVer" Foreground="{StaticResource Muted}" FontWeight="SemiBold"/></Border>
            <Button x:Name="btnUpdate" Style="{StaticResource Glass}" Height="32" Padding="12,0" Margin="0,0,8,0" ToolTip="Auf Update prüfen">
              <StackPanel Orientation="Horizontal"><TextBlock FontFamily="Segoe Fluent Icons,Segoe MDL2 Assets" Text="&#xE777;" Margin="0,0,7,0" FontSize="13"/><TextBlock Text="Update"/></StackPanel></Button>
            <Border x:Name="pillAdmin" CornerRadius="9" Background="#44241046" Padding="10,6"><TextBlock x:Name="lblAdmin" FontWeight="SemiBold"/></Border>
          </StackPanel>
        </Grid>
      </Border>

      <!-- Optionen -->
      <Border Grid.Row="1" Style="{StaticResource Card}" Margin="0,0,0,12">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <TextBlock Text="Nickname:" VerticalAlignment="Center" Margin="0,0,8,0"/>
            <TextBox x:Name="txtNick" Width="160" VerticalAlignment="Center"/>
            <Button x:Name="btnNick" Style="{StaticResource Glass}" Content="Speichern" Width="100" Height="30" Margin="8,0,0,0"/>
          </StackPanel>
          <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
            <CheckBox x:Name="tglAuto" Style="{StaticResource Toggle}" Content="Mit Windows starten" Margin="0,0,20,0"/>
            <CheckBox x:Name="tglDel" Style="{StaticResource Toggle}" Content="Nach Installation löschen"/>
          </StackPanel>
        </Grid>
      </Border>

      <!-- Mitte: Pakete + Protokoll -->
      <Grid Grid.Row="2">
        <Grid.RowDefinitions><RowDefinition Height="2*"/><RowDefinition Height="12"/><RowDefinition Height="3*"/></Grid.RowDefinitions>
        <Border Style="{StaticResource Card}">
          <DockPanel>
            <TextBlock DockPanel.Dock="Top" Text="EMPFANGENE PAKETE" Style="{StaticResource Cap}" Margin="0,0,0,8"/>
            <DataGrid x:Name="grid" AutoGenerateColumns="False" Background="Transparent" BorderThickness="0" GridLinesVisibility="Horizontal" HorizontalGridLinesBrush="#18FFFFFF" HeadersVisibility="Column" RowBackground="#22321E57" AlternatingRowBackground="#11321E57" IsReadOnly="True" Foreground="White" SelectionMode="Single" RowHeight="30">
              <DataGrid.ColumnHeaderStyle><Style TargetType="DataGridColumnHeader"><Setter Property="Background" Value="#20FFFFFF"/><Setter Property="Foreground" Value="#CBBEEA"/><Setter Property="FontWeight" Value="Bold"/><Setter Property="FontSize" Value="11.5"/><Setter Property="Padding" Value="10,6"/><Setter Property="BorderThickness" Value="0"/></Style></DataGrid.ColumnHeaderStyle>
              <DataGrid.CellStyle><Style TargetType="DataGridCell"><Setter Property="BorderThickness" Value="0"/><Setter Property="Padding" Value="8,0"/><Setter Property="Foreground" Value="White"/><Style.Triggers><Trigger Property="IsSelected" Value="True"><Setter Property="Background" Value="#405C7CFA"/><Setter Property="Foreground" Value="White"/></Trigger></Style.Triggers></Style></DataGrid.CellStyle>
              <DataGrid.Columns>
                <DataGridTextColumn Header="Programm" Binding="{Binding Name}" Width="2*"/>
                <DataGridTextColumn Header="Art" Binding="{Binding Art}" Width="70"/>
                <DataGridTextColumn Header="Größe" Binding="{Binding Groesse}" Width="80"/>
                <DataGridTextColumn Header="Von" Binding="{Binding Von}" Width="90"/>
                <DataGridTextColumn Header="Status" Binding="{Binding Status}" Width="*"/>
              </DataGrid.Columns>
            </DataGrid>
          </DockPanel>
        </Border>
        <Border Grid.Row="2" Style="{StaticResource Card}">
          <Grid>
            <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="*"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
            <TextBlock Grid.Row="0" Text="DETAILS" Style="{StaticResource Cap}" Margin="0,0,0,8"/>
            <TextBox x:Name="txtLog" Grid.Row="1" IsReadOnly="True" TextWrapping="NoWrap" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Auto" Background="#55140826" BorderThickness="0" FontFamily="Consolas" FontSize="12.5" Foreground="White" Height="Auto"/>
            <Grid Grid.Row="2" Margin="0,8,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <TextBlock Text="Installieren nach:" VerticalAlignment="Center" Margin="0,0,8,0"/>
              <TextBox x:Name="txtTarget" Grid.Column="1" VerticalAlignment="Center" IsEnabled="False"/>
              <Button x:Name="btnTarget" Grid.Column="2" Style="{StaticResource Glass}" Content="Ändern..." Width="100" Height="30" Margin="8,0,0,0" IsEnabled="False"/>
              <Button x:Name="btnTargetReset" Grid.Column="3" Style="{StaticResource Glass}" Content="Standard" Width="100" Height="30" Margin="8,0,0,0" IsEnabled="False"/>
            </Grid>
            <Grid Grid.Row="3" Margin="0,10,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <Button x:Name="btnInstall" Grid.Column="0" Style="{StaticResource Glass}" Content="Installieren" Width="150" Height="42" Margin="0,0,10,0" IsEnabled="False"/>
              <Button x:Name="btnTrash" Grid.Column="1" Style="{StaticResource Glass}" Content="Paket löschen" Width="140" Height="42" IsEnabled="False"/>
              <ProgressBar x:Name="prog" Grid.Column="2" Height="8" VerticalAlignment="Center" Margin="16,0" Minimum="0" Maximum="100" Visibility="Collapsed" Foreground="#5C7CFA" Background="#22000000" BorderThickness="0"/>
              <TextBlock x:Name="progLabel" Grid.Column="2" Foreground="{StaticResource Muted}" VerticalAlignment="Center" HorizontalAlignment="Right" Margin="0,0,10,0"/>
            </Grid>
          </Grid>
        </Border>
      </Grid>

      <!-- unten: Aktionen + Ordner -->
      <Border Grid.Row="3" Style="{StaticResource Card}" Margin="0,12,0,0">
        <Grid>
          <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <Button x:Name="btnHelp" Grid.Row="0" Grid.Column="0" Style="{StaticResource Glass}" Height="40" Margin="0,0,6,6">
            <StackPanel Orientation="Horizontal"><TextBlock FontFamily="Segoe Fluent Icons,Segoe MDL2 Assets" Text="&#xE8F2;" Margin="0,0,8,0"/><TextBlock Text="IT-Hilfe anfordern"/></StackPanel></Button>
          <Button x:Name="btnBlip" Grid.Row="0" Grid.Column="1" Style="{StaticResource Glass}" Height="40" Margin="6,0,0,6">
            <StackPanel Orientation="Horizontal"><TextBlock FontFamily="Segoe Fluent Icons,Segoe MDL2 Assets" Text="&#xE838;" Margin="0,0,8,0"/><TextBlock Text="Blip öffnen"/></StackPanel></Button>
          <Button x:Name="btnFolder" Grid.Row="1" Grid.Column="0" Style="{StaticResource Glass}" Height="40" Margin="0,0,6,0">
            <StackPanel Orientation="Horizontal"><TextBlock FontFamily="Segoe Fluent Icons,Segoe MDL2 Assets" Text="&#xE8B7;" Margin="0,0,8,0"/><TextBlock x:Name="lblFolder" Text="Blip-Ordner..."/></StackPanel></Button>
          <Button x:Name="btnGames" Grid.Row="1" Grid.Column="1" Style="{StaticResource Glass}" Height="40" Margin="6,0,0,0">
            <StackPanel Orientation="Horizontal"><TextBlock FontFamily="Segoe Fluent Icons,Segoe MDL2 Assets" Text="&#xE7FC;" Margin="0,0,8,0"/><TextBlock x:Name="lblGames" Text="Games-Ordner..."/></StackPanel></Button>
        </Grid>
      </Border>
    </Grid>
    <Grid x:Name="eggOverlay" Visibility="Collapsed" Background="#E6000000">
      <Image x:Name="eggImg" Visibility="Collapsed" Stretch="Uniform" Margin="30"/>
      <MediaElement x:Name="eggVideo" Visibility="Collapsed" LoadedBehavior="Manual" UnloadedBehavior="Stop" Stretch="Uniform" Margin="30"/>
      <TextBlock Text="● klick zum Schließen" Foreground="#99FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Bottom" Margin="0,0,0,18" FontSize="13"/>
    </Grid>
  </Grid>
</Window>
"@

try { $win = [Windows.Markup.XamlReader]::Parse($xamlStr) } catch { $ix = $_.Exception; while ($ix.InnerException) { $ix = $ix.InnerException }; [void][System.Windows.Forms.MessageBox]::Show("Oberfläche konnte nicht geladen werden:`n`n$($ix.Message)", 'HMO Empfänger', 'OK', 'Error'); exit 3 }
function E($n) { $win.FindName($n) }
$grid = E grid; $txtLog = E txtLog; $prog = E prog; $progLabel = E progLabel
$btnInstall = E btnInstall; $btnTrash = E btnTrash; $txtTarget = E txtTarget; $btnTarget = E btnTarget; $btnTargetReset = E btnTargetReset
$lblOnline = E lblOnline; $lblVer = E lblVer; $lblAdmin = E lblAdmin; $pillAdmin = E pillAdmin; $eggOverlay = E eggOverlay; $eggVideo = E eggVideo; $eggImg = E eggImg; $logoBox = E logoBox
$txtNick = E txtNick; $btnNick = E btnNick; $tglAuto = E tglAuto; $tglDel = E tglDel
$btnHelp = E btnHelp; $btnBlip = E btnBlip; $btnFolder = E btnFolder; $btnGames = E btnGames; $lblFolder = E lblFolder; $lblGames = E lblGames; $btnUpdate = E btnUpdate
$script:logBox = $txtLog; $script:prog = $prog; $script:progLabel = $progLabel
$lblVer.Text = "v$AppVersion"
if ($isAdmin) { $lblAdmin.Text = '● Admin'; $lblAdmin.Foreground = '#34D399' } else { $lblAdmin.Text = '● kein Admin'; $lblAdmin.Foreground = '#F85A5A' }
$txtNick.Text = $cfg.Nick; $tglDel.IsChecked = $cfg.Loeschen; $tglAuto.IsChecked = (Test-Autostart)
$lblFolder.Text = "Blip-Ordner: $(Split-Path $cfg.Ordner -Leaf)"; $lblGames.Text = "Games: $($cfg.Games)"

$script:pkgItems = New-Object System.Collections.ObjectModel.ObservableCollection[object]
$grid.ItemsSource = $script:pkgItems

# ---------------- Paketliste
$script:busy = $false; $script:lastSnap = ''; $script:overrides = @{}
function Get-PkgKey($f) { "$($f.Name)|$($f.Length)" }
function Get-Sel { $grid.SelectedItem }
function Test-CanChangeSel($m) { Test-CanChangeDir $m }
function Update-List([bool]$announce) {
    $folder = $cfg.Ordner; if (-not (Test-Path $folder)) { return }
    $all = @(Get-ChildItem -LiteralPath $folder -File -ErrorAction SilentlyContinue)
    $pkgs = @($all | Where-Object { $_.Name -like '*.blip.zip' } | Sort-Object LastWriteTime -Descending)
    $snap = ($all | Where-Object { $_.Extension -match '^\.(zip|rar|7z)$' } | ForEach-Object { "$($_.Name)|$($_.Length)|$($_.LastWriteTime.Ticks)" }) -join ';'
    if ($snap -eq $script:lastSnap) { return }
    $script:lastSnap = $snap
    $selPath = $null; if ($grid.SelectedItem) { $selPath = $grid.SelectedItem.Path }
    $neu = $false; $known = @($script:pkgItems | ForEach-Object { $_.Path })
    $script:pkgItems.Clear()
    foreach ($f in $pkgs) {
        $m = Read-Manifest $f.FullName; if (-not $m) { continue }
        if (Update-OnlineFromManifest $m) { [void](Send-Status $script:stateText); Update-OnlinePill }
        $key = Get-PkgKey $f; $fa = Find-Archive $f.FullName $m
        $art = 'Setup'; if (Test-Portable $m) { $art = 'Portable' }
        $sz = ''; if ($m.groesse) { $sz = Format-Size $m.groesse }
        $stat = 'bereit'; if ($installed.ContainsKey($key)) { $stat = '✓ installiert' } elseif (-not $fa.Ready) { $stat = $fa.Status }
        $o = [pscustomobject]@{ Name = [string]$m.name; Art = $art; Groesse = $sz; Von = [string]$m.von; Status = $stat; Path = $f.FullName; Key = $key; M = $m; Ready = $fa.Ready; Archive = $fa.Path }
        [void]$script:pkgItems.Add($o)
        if ($f.FullName -eq $selPath) { $grid.SelectedItem = $o }
        if ($known -notcontains $f.FullName) { $neu = $true }
    }
    if ($announce -and $neu) { try { [System.Media.SystemSounds]::Asterisk.Play() } catch {}; if ($script:notify) { $script:notify.ShowBalloonTip(5000, 'HMO Empfänger', 'Ein neues Paket ist angekommen.', 'Info') }; $win.Activate() | Out-Null }
    Show-Selected
}
function Update-TargetBox($s) {
    if (-not $s) { $txtTarget.Text = ''; $txtTarget.IsEnabled = $false; $btnTarget.IsEnabled = $false; $btnTargetReset.IsEnabled = $false; return }
    $can = Test-CanChangeDir $s.M; $ov = ''; if ($script:overrides.ContainsKey($s.Key)) { $ov = $script:overrides[$s.Key] }
    $d = Get-TargetDir $s.M $ov; if (-not $d) { $d = '(wird nach der Installation erkannt)' }
    $txtTarget.Text = $d; $txtTarget.IsEnabled = $false; $btnTarget.IsEnabled = $can; $btnTargetReset.IsEnabled = ($can -and [bool]$ov)
}
function Show-Selected {
    if ($script:busy) { return }
    $s = Get-Sel
    $btnInstall.IsEnabled = [bool]($s -and $s.Ready); $btnTrash.IsEnabled = [bool]$s
    Update-TargetBox $s
    if (-not $s) { if ($script:pkgItems.Count -gt 0) { $txtLog.Text = 'Wähle oben ein Paket aus.' } else { $txtLog.Text = 'Warte auf Pakete von Blip... (Dateien mit der Endung .blip.zip)' }; return }
    $ov = ''; if ($script:overrides.ContainsKey($s.Key)) { $ov = $script:overrides[$s.Key] }
    $t = (Get-PlanText $s.M $ov) + "`r`n`r`n"
    if ($s.Ready) { $t += 'Klicke auf "Installieren", um alles automatisch auszuführen.' } else { $t += "Noch nicht bereit: $((Find-Archive $s.Path $s.M).Status). Das Archiv muss ebenfalls per Blip ankommen." }
    $txtLog.Text = $t
}

# ---------------- Online
function Update-OnlinePill {
    if (-not $cfg.OnlineKey) { $lblOnline.Text = '○ Offline-Modus'; $lblOnline.Foreground = '#9AA3B2' }
    elseif ($script:onlineOk) { $lblOnline.Text = "● Online als $(Get-DisplayName)"; $lblOnline.Foreground = '#34D399' }
    else { $lblOnline.Text = '● Keine Verbindung'; $lblOnline.Foreground = '#FBBF24' }
}

# ---------------- Ereignisse
$grid.Add_SelectionChanged({ Show-Selected })
$btnNick.Add_Click({ $cfg.Nick = $txtNick.Text.Trim(); Save-Config; $script:onlineOk = Send-Status $script:stateText; Update-OnlinePill })
$tglDel.Add_Click({ $cfg.Loeschen = [bool]$tglDel.IsChecked; Save-Config })
$tglAuto.Add_Click({
    $want = [bool]$tglAuto.IsChecked
    if (Set-Autostart $want) { Set-Status2 ("Autostart " + $(if ($want) { 'ein' } else { 'aus' })) } else { $tglAuto.IsChecked = (Test-Autostart); [void][System.Windows.Forms.MessageBox]::Show('Autostart konnte nicht geändert werden (Adminrechte nötig).', 'Autostart') }
})
function Set-Status2($t) { $progLabel.Text = $t }
$btnTarget.Add_Click({
    $s = Get-Sel; if (-not $s) { return }
    $def = Get-TargetDir $s.M ''; $leaf = ''; if ($def) { $leaf = Split-Path $def -Leaf }; if (-not $leaf) { $leaf = ([string]$s.M.name) -replace '[\\/:*?"<>|]', '_' }
    $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = "Wohin soll '$($s.M.name)'? Der Ordner '$leaf' wird darin angelegt."
    $cur = Get-TargetDir $s.M (if ($script:overrides.ContainsKey($s.Key)) { $script:overrides[$s.Key] } else { '' }); if ($cur) { $d.SelectedPath = Split-Path $cur }
    if ($d.ShowDialog() -ne 'OK') { return }
    $sel = $d.SelectedPath.TrimEnd('\'); if ((Split-Path $sel -Leaf) -ieq $leaf) { $new = $sel } else { $new = Join-Path $sel $leaf }
    $script:overrides[$s.Key] = $new; Show-Selected
})
$btnTargetReset.Add_Click({ $s = Get-Sel; if ($s) { [void]$script:overrides.Remove($s.Key); Show-Selected } })
$btnInstall.Add_Click({
    $s = Get-Sel; if (-not $s -or -not $s.Ready) { return }
    $ov = ''; if ($script:overrides.ContainsKey($s.Key)) { $ov = $script:overrides[$s.Key] }
    if ([System.Windows.Forms.MessageBox]::Show("Paket '$($s.M.name)' von $($s.M.von) jetzt installieren?`n`n" + (Get-PlanText $s.M $ov), 'Installieren', 'YesNo', 'Question') -ne 'Yes') { return }
    $script:busy = $true; $script:pkgTimer.Stop()
    $btnInstall.IsEnabled = $false; $btnTrash.IsEnabled = $false; $grid.IsEnabled = $false
    $txtLog.Clear()
    $script:stateText = "installiert $($s.M.name)"; [void](Send-Status $script:stateText)
    $ok = Install-BlipPackage $s.Path $s.M $true $ov
    $script:stateText = 'bereit'; $grid.IsEnabled = $true; $script:busy = $false
    if ($ok) {
        $installed[$s.Key] = $true; Save-Done; Add-Program ([string]$s.M.name); [void](Send-Status $script:stateText)
        if ($tglDel.IsChecked) { Remove-Item -LiteralPath $s.Path -Force -ErrorAction SilentlyContinue; if (-not $s.M._imPaket -and $script:lastArchive) { Remove-Item -LiteralPath $script:lastArchive -Force -ErrorAction SilentlyContinue }; Write-Log 'Paket und Archiv gelöscht.' }
        [void][System.Windows.Forms.MessageBox]::Show("'$($s.M.name)' ist fertig.", 'Fertig', 'OK', 'Information')
    } else { [void][System.Windows.Forms.MessageBox]::Show('Das hat nicht geklappt. Details im Protokoll.', 'Fehler', 'OK', 'Error') }
    $keep = $txtLog.Text; $script:lastSnap = ''; Update-List $false; $txtLog.Text = $keep
    $btnInstall.IsEnabled = $true; $btnTrash.IsEnabled = $true; $script:pkgTimer.Start()
})
$btnTrash.Add_Click({
    $s = Get-Sel; if (-not $s) { return }
    $files = @($s.Path); if ($s.Archive) { $files += $s.Archive }
    if ([System.Windows.Forms.MessageBox]::Show("Diese Dateien endgültig löschen?`n`n" + (($files | ForEach-Object { [IO.Path]::GetFileName($_) }) -join "`n"), 'Löschen', 'YesNo', 'Question') -ne 'Yes') { return }
    foreach ($f in $files) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue }
    $script:lastSnap = ''; Update-List $false
})
$btnFolder.Add_Click({ $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = 'Ordner, in den Blip empfangene Dateien speichert'; $d.SelectedPath = $cfg.Ordner; if ($d.ShowDialog() -eq 'OK') { $cfg.Ordner = $d.SelectedPath; Save-Config; $lblFolder.Text = "Blip-Ordner: $(Split-Path $cfg.Ordner -Leaf)"; $script:lastSnap = ''; Update-List $false } })
$btnGames.Add_Click({ $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = 'Ordner für portable Spiele (z.B. D:\Games)'; $d.SelectedPath = $cfg.Games; if ($d.ShowDialog() -eq 'OK') { $cfg.Games = $d.SelectedPath; Save-Config; $lblGames.Text = "Games: $($cfg.Games)"; Show-Selected } })
$btnBlip.Add_Click({
    $menus = @("$env:APPDATA\Microsoft\Windows\Start Menu", "$env:ProgramData\Microsoft\Windows\Start Menu", "$env:USERPROFILE\Desktop")
    $lnk = Get-ChildItem -Path $menus -Filter 'Blip*.lnk' -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($lnk) { Start-Process $lnk.FullName } else { [void][System.Windows.Forms.MessageBox]::Show('Blip wurde nicht gefunden. Bitte Blip manuell öffnen.', 'Blip') }
})
$btnHelp.Add_Click({
    if (-not $cfg.OnlineKey -or -not $cfg.Name) { Show-ItDialog 'IT-Hilfe' 'Online-Zugang fehlt. Du musst erst ein Paket von deinem Admin bekommen haben.' ''; return }
    Clear-AdminCode
    $script:helpRequest = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    if (Send-Status $script:stateText) {
        $script:helpPoll.Start()
        Show-ItDialog 'IT-Hilfe angefordert' "Deine Anfrage wurde an deinen Admin geschickt.`n`nSobald er dir einen Code schickt, öffnet sich die Windows-Schnellhilfe und der Code erscheint hier mit einem Kopieren-Knopf. Lass dieses Fenster offen." ''
    } else { Show-ItDialog 'IT-Hilfe' 'Anfrage konnte nicht gesendet werden (keine Verbindung).' '' }
})

# ---------------- Foto als Fenster-Icon (Titelleiste + Taskleiste)
try { if (Test-Path $logoPath) { $bi = New-Object System.Windows.Media.Imaging.BitmapImage; $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.UriSource = [Uri]$logoPath; $bi.EndInit(); $bi.Freeze(); $win.Icon = $bi } } catch {}

# ---------------- Easter Eggs:  Admin-Pille spammen -> Video   |   Logo anklicken -> Icon wechselt durch die Bilder
$script:vidClicks = 0; $script:vidLast = [DateTime]::MinValue
$script:logoIdx = 0
$script:eggImgs = @()
$eggFile = Join-Path $AppDir 'easter.mp4'
$eggDir = Join-Path $env:LOCALAPPDATA 'BlipTools\egg'
# Bilder kommen aus Firebase (gruppen-privat), werden lokal zwischengespeichert
function Sync-EggImages {
    try { New-Item -ItemType Directory -Force -Path $eggDir | Out-Null } catch {}
    if ($cfg.OnlineUrl -and $cfg.OnlineKey) {
        try {
            $uri = "$($cfg.OnlineUrl.TrimEnd('/'))/$($cfg.OnlineKey)/assets/egg.json?t=$([DateTime]::UtcNow.Ticks)"
            $raw = (Invoke-WebRequest -Uri $uri -TimeoutSec 10 -UseBasicParsing).Content
            $arr = @(($raw | ConvertFrom-Json) | Where-Object { $_ })
            $bytes = New-Object System.Collections.ArrayList
            foreach ($b64 in $arr) { try { [void]$bytes.Add([Convert]::FromBase64String([string]$b64)) } catch {} }
            if ($bytes.Count -gt 0) {
                Get-ChildItem -LiteralPath $eggDir -Filter '*.jpg' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
                for ($i = 0; $i -lt $bytes.Count; $i++) { [IO.File]::WriteAllBytes((Join-Path $eggDir ("{0:D2}.jpg" -f $i)), $bytes[$i]) }
            }
        } catch {}
    }
    $script:eggImgs = @(Get-ChildItem -LiteralPath $eggDir -Filter '*.jpg' -ErrorAction SilentlyContinue | Sort-Object Name | ForEach-Object { $_.FullName })
}
function Set-LogoImage([string]$path) {
    try {
        $bi = New-Object System.Windows.Media.Imaging.BitmapImage
        $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.UriSource = [Uri]$path; $bi.EndInit(); $bi.Freeze()
        $br = New-Object System.Windows.Media.ImageBrush $bi; $br.Stretch = 'UniformToFill'
        $logoBox.Background = $br
    } catch {}
}
function Show-EggVideo {
    if (-not (Test-Path $eggFile)) { return }
    $eggImg.Source = $null; $eggImg.Visibility = 'Collapsed'
    $eggVideo.Visibility = 'Visible'; $eggOverlay.Visibility = 'Visible'
    $eggVideo.Source = [Uri]$eggFile; $eggVideo.Position = [TimeSpan]::Zero; $eggVideo.Play()
}
function Close-Egg { try { $eggVideo.Stop() } catch {}; $eggOverlay.Visibility = 'Collapsed'; $eggVideo.Source = $null; $eggVideo.Visibility = 'Collapsed'; $eggImg.Source = $null; $eggImg.Visibility = 'Collapsed' }
$eggOverlay.Add_MouseLeftButtonUp({ Close-Egg })
$eggVideo.Add_MediaEnded({ Close-Egg })
# Logo oben links anklicken -> Icon wechselt durch die Bilder (am Ende zurueck zum Original)
$logoBox.Add_MouseLeftButtonUp({
    $imgs = @($script:eggImgs)
    if ($imgs.Count -eq 0) { return }
    $script:logoIdx = ($script:logoIdx + 1) % ($imgs.Count + 1)
    if ($script:logoIdx -eq 0) { Set-LogoImage $logoPath } else { Set-LogoImage $imgs[$script:logoIdx - 1] }
})
# Admin-Pille oben rechts spammen -> Video abspielen
$pillAdmin.Add_MouseLeftButtonUp({
    $now = [DateTime]::Now
    if (($now - $script:vidLast).TotalSeconds -gt 2) { $script:vidClicks = 0 }
    $script:vidLast = $now; $script:vidClicks++
    if ($script:vidClicks -ge 5) { $script:vidClicks = 0; Show-EggVideo }
})

# ---------------- Tray-Icon
$script:notify = New-Object System.Windows.Forms.NotifyIcon
try { if (Test-Path $logoPath) { $tb = New-Object System.Drawing.Bitmap $logoPath; $script:notify.Icon = [System.Drawing.Icon]::FromHandle($tb.GetHicon()) } else { $exe2 = Join-Path (Split-Path $AppDir) 'BlipEmpfaenger.exe'; if (Test-Path $exe2) { $script:notify.Icon = [System.Drawing.Icon]::ExtractAssociatedIcon($exe2) } else { $script:notify.Icon = [System.Drawing.SystemIcons]::Application } } } catch { $script:notify.Icon = [System.Drawing.SystemIcons]::Application }
$script:notify.Text = 'HMO Empfänger'; $script:notify.Visible = $true
$menu = New-Object System.Windows.Forms.ContextMenuStrip
$miOpen = $menu.Items.Add('Öffnen'); $miExit = $menu.Items.Add('Beenden')
$script:notify.ContextMenuStrip = $menu
$script:reallyClose = $false
function Show-Win { $win.Show(); $win.WindowState = 'Normal'; $win.Activate() | Out-Null }
$miOpen.Add_Click({ Show-Win })
$script:notify.Add_MouseDoubleClick({ Show-Win })
$miExit.Add_Click({ $script:reallyClose = $true; $win.Close() })

# ---------------- Glas + Start
$win.Add_SourceInitialized({
    $h = (New-Object System.Windows.Interop.WindowInteropHelper $win).Handle
    [System.Windows.Interop.HwndSource]::FromHwnd($h).CompositionTarget.BackgroundColor = [System.Windows.Media.Colors]::Transparent
    $dark = 1; [void][Blip.Glass]::DwmSetWindowAttribute($h, 20, [ref]$dark, 4)
    $m = New-Object Blip.Glass+MARGINS; $m.L = -1; $m.R = -1; $m.T = -1; $m.B = -1; [void][Blip.Glass]::DwmExtendFrameIntoClientArea($h, [ref]$m)
    $bd = 3; [void][Blip.Glass]::DwmSetWindowAttribute($h, 38, [ref]$bd, 4)

    try { if (Test-Path $logoPath) { $tbmp = New-Object System.Drawing.Bitmap $logoPath; $hic = $tbmp.GetHicon(); [void][Blip.Glass]::SendMessage($h, 0x80, [IntPtr]1, $hic); [void][Blip.Glass]::SendMessage($h, 0x80, [IntPtr]0, $hic) } } catch {}
})
$win.Add_Closing({ param($s, $e) if (-not $script:reallyClose) { $e.Cancel = $true; $win.Hide() } })

# Auf Update pruefen (interactive=true -> Rueckmeldung per Dialog, auch wenn schon aktuell)
function Invoke-UpdateCheck([bool]$interactive) {
    if ($script:busy) { if ($interactive) { Show-ItDialog 'Update' 'Gerade läuft eine Installation. Bitte warte, bis sie fertig ist.' '' }; return }
    if (-not $UpdateUrl) { if ($interactive) { Show-ItDialog 'Update' 'Es ist keine Update-Adresse hinterlegt.' '' }; return }
    if ($interactive) { $btnUpdate.IsEnabled = $false; $lblVer.Text = 'Suche Update...'; Invoke-UiEvents }
    $info = $null; try { $info = Get-UpdateInfo } catch {}
    if ($info) {
        $lblVer.Text = "Update v$($info.version)..."; Invoke-UiEvents
        try {
            $mode = Install-AppUpdate $info @('BlipEmpfaenger.ps1', 'logo.png')
            [void](Send-Status 'offline')
            if ($mode -eq 'direct') { Restart-App } else { [Environment]::Exit(0) }
        }
        catch { $lblVer.Text = "v$AppVersion"; if ($interactive) { $btnUpdate.IsEnabled = $true; Show-ItDialog 'Update fehlgeschlagen' "Das Update konnte nicht installiert werden:`n`n$($_.Exception.Message)" '' } }
    } else {
        $lblVer.Text = "v$AppVersion"
        if ($interactive) { $btnUpdate.IsEnabled = $true; Show-ItDialog 'Kein Update' "Du hast bereits die neueste Version (v$AppVersion)." '' }
    }
}
$btnUpdate.Add_Click({ Invoke-UpdateCheck $true })
$script:pkgTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:pkgTimer.Interval = [TimeSpan]::FromSeconds(3); $script:pkgTimer.Add_Tick({ if (-not $script:busy) { Update-List $true } })
$script:hbTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:hbTimer.Interval = [TimeSpan]::FromSeconds(30); $script:hbTimer.Add_Tick({ $script:onlineOk = Send-Status $script:stateText; Update-OnlinePill })
$script:updTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:updTimer.Interval = [TimeSpan]::FromMinutes(30); $script:updTimer.Add_Tick({ Invoke-UpdateCheck $false })
# IT-Hilfe: auf den Code vom Admin warten
$script:helpPoll = New-Object System.Windows.Threading.DispatcherTimer; $script:helpPoll.Interval = [TimeSpan]::FromSeconds(4)
$script:helpPoll.Add_Tick({
    $c = Get-AdminCode
    if ($c) {
        $script:helpPoll.Stop(); $script:helpRequest = 0; [void](Send-Status $script:stateText); Clear-AdminCode
        [void](Start-QuickAssist)
        Show-ItDialog 'Code von deinem Admin' "Die Windows-Schnellhilfe ist offen. Gib diesen Code unter 'Code eingeben' / 'Hilfe erhalten' ein, damit sich dein Admin verbinden kann:" $c
    }
})

$win.Add_Loaded({
    if ($script:startTray) { $win.Hide() }
    Update-OnlinePill; Update-List $false; Show-Selected; $script:pkgTimer.Start()
    $script:onlineOk = Send-Status $script:stateText; Update-OnlinePill; $script:hbTimer.Start()
    try { Sync-EggImages } catch {}
    Invoke-UpdateCheck $false
    $script:updTimer.Start()
})
$win.Add_Closed({ $script:pkgTimer.Stop(); $script:hbTimer.Stop(); $script:updTimer.Stop(); $script:helpPoll.Stop(); [void](Send-Status 'offline'); if ($script:notify) { $script:notify.Visible = $false; $script:notify.Dispose() } })

$app = New-Object System.Windows.Application
[void]$app.Run($win)
