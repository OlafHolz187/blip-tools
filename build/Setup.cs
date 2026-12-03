// Installer für Blip Empfänger (/define:RECV) bzw. Blip Admin (/define:ADMIN).
// Die Programmdateien stecken als eingebettete Ressource "payload.zip" in der EXE.
// Aufruf mit /uninstall entfernt das Programm wieder.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.IO.Compression;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;
using Microsoft.Win32;

#if RECV
[assembly: AssemblyTitle("Blip Empfänger Setup")]
#else
[assembly: AssemblyTitle("Blip Admin Setup")]
#endif
[assembly: AssemblyCompany("Blip Tools")]
[assembly: AssemblyProduct("Blip Tools")]
[assembly: AssemblyDescription("Installationsprogramm")]
[assembly: AssemblyCopyright("Blip Tools")]
[assembly: AssemblyVersion("2.0.13.0")]
[assembly: AssemblyFileVersion("2.0.13.0")]

static class Cfg
{
#if RECV
    public const string Name = "HMO Empfänger";
    public const string Exe = "BlipEmpfaenger.exe";
    public const string Key = "BlipEmpfaenger";
    public const string Sub = "Pakete von deinen Freunden automatisch installieren";
    public static readonly bool Machine = true;   // braucht Adminrechte, landet in "Programme"
    public static string DefaultDir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Blip Empfaenger"); } }
#else
    public const string Name = "HMO Admin";
    public const string Exe = "BlipAdmin.exe";
    public const string Key = "BlipAdmin";
    public const string Sub = "Pakete für deine Freunde bauen und verschicken";
    public static readonly bool Machine = true;   // nach Program Files, von Virenscannern als vertrauenswürdig behandelt
    public static string DefaultDir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "Blip Admin"); } }
#endif
    public static RegistryKey Root { get { return Machine ? Registry.LocalMachine : Registry.CurrentUser; } }
    public const string UninstKey = @"Software\Microsoft\Windows\CurrentVersion\Uninstall\";
}

static class Native
{
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr h, int a, ref int v, int s);
}

static class Pal
{
    public static readonly Color Bg = Color.FromArgb(16, 17, 21);
    public static readonly Color Surface = Color.FromArgb(28, 30, 37);
    public static readonly Color Raised = Color.FromArgb(44, 47, 57);
    public static readonly Color Text = Color.FromArgb(240, 242, 246);
    public static readonly Color Muted = Color.FromArgb(140, 146, 160);
    public static readonly Color A1 = Color.FromArgb(92, 124, 250);
    public static readonly Color A2 = Color.FromArgb(168, 85, 247);
    public static readonly Color Good = Color.FromArgb(64, 192, 132);
    public static readonly Color Bad = Color.FromArgb(240, 82, 82);

    public static GraphicsPath Round(Rectangle r, int rad)
    {
        var p = new GraphicsPath(); int d = rad * 2;
        p.AddArc(r.X, r.Y, d, d, 180, 90); p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90); p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        p.CloseFigure(); return p;
    }
}

// Runder Button mit Verlauf und Hover-Effekt
class FancyButton : Control
{
    public bool Primary = true;
    bool hover, down;
    public FancyButton()
    {
        SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint | ControlStyles.SupportsTransparentBackColor, true);
        Cursor = Cursors.Hand; Font = new Font("Segoe UI Semibold", 11f); BackColor = Color.Transparent;
    }
    protected override void OnMouseEnter(EventArgs e) { hover = true; Invalidate(); base.OnMouseEnter(e); }
    protected override void OnMouseLeave(EventArgs e) { hover = false; down = false; Invalidate(); base.OnMouseLeave(e); }
    protected override void OnMouseDown(MouseEventArgs e) { down = true; Invalidate(); base.OnMouseDown(e); }
    protected override void OnMouseUp(MouseEventArgs e) { down = false; Invalidate(); base.OnMouseUp(e); }
    protected override void OnEnabledChanged(EventArgs e) { Invalidate(); base.OnEnabledChanged(e); }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.SmoothingMode = SmoothingMode.AntiAlias;
        g.Clear(Parent != null ? Parent.BackColor : Pal.Bg);
        var r = new Rectangle(0, 0, Width - 1, Height - 1);
        using (var path = Pal.Round(r, 10))
        {
            if (!Enabled) { using (var b = new SolidBrush(Pal.Raised)) g.FillPath(b, path); }
            else if (Primary)
            {
                Color c1 = Pal.A1, c2 = Pal.A2;
                if (hover) { c1 = ControlPaint.Light(c1, 0.25f); c2 = ControlPaint.Light(c2, 0.25f); }
                if (down) { c1 = ControlPaint.Dark(c1, 0.05f); c2 = ControlPaint.Dark(c2, 0.05f); }
                using (var b = new LinearGradientBrush(r, c1, c2, 0f)) g.FillPath(b, path);
            }
            else { using (var b = new SolidBrush(hover ? Color.FromArgb(58, 62, 74) : Pal.Raised)) g.FillPath(b, path); }
        }
        TextRenderer.DrawText(g, Text, Font, r, Enabled ? Color.White : Pal.Muted, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
    }
}

// Schlanker Fortschrittsbalken mit Verlauf
class Bar : Control
{
    int val;
    public int Value { get { return val; } set { val = Math.Max(0, Math.Min(100, value)); Invalidate(); } }
    public Bar() { SetStyle(ControlStyles.AllPaintingInWmPaint | ControlStyles.OptimizedDoubleBuffer | ControlStyles.UserPaint, true); }
    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.SmoothingMode = SmoothingMode.AntiAlias; g.Clear(Parent.BackColor);
        var r = new Rectangle(0, 0, Width - 1, Height - 1);
        using (var p = Pal.Round(r, Height / 2)) using (var b = new SolidBrush(Pal.Raised)) g.FillPath(b, p);
        int w = (int)((Width - 1) * val / 100.0);
        if (w > Height)
        {
            var fr = new Rectangle(0, 0, w, Height - 1);
            using (var p = Pal.Round(fr, Height / 2)) using (var b = new LinearGradientBrush(new Rectangle(0, 0, Width, Height), Pal.A1, Pal.A2, 0f)) g.FillPath(b, p);
        }
    }
}

class SetupForm : Form
{
    readonly bool uninstall;
    Label title, sub, status;
    TextBox dirBox; Button browse;
    CheckBox chkDesk, chkStart;
    FancyButton go, cancel;
    Bar bar;
    Panel optPanel;
    bool done;

    public SetupForm(bool uninstall)
    {
        this.uninstall = uninstall;
        Text = Cfg.Name + (uninstall ? " entfernen" : " installieren");
        FormBorderStyle = FormBorderStyle.FixedSingle; MaximizeBox = false;
        ClientSize = new Size(620, 400); StartPosition = FormStartPosition.CenterScreen;
        BackColor = Pal.Bg; ForeColor = Pal.Text; Font = new Font("Segoe UI", 10f);
        try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
        DoubleBuffered = true;

        title = new Label { Text = Cfg.Name, Font = new Font("Segoe UI Semibold", 22f), AutoSize = true, Location = new Point(132, 46), BackColor = Color.Transparent };
        sub = new Label { Text = uninstall ? "Programm vom PC entfernen" : Cfg.Sub, ForeColor = Pal.Muted, AutoSize = true, Location = new Point(136, 92), BackColor = Color.Transparent };
        Controls.Add(title); Controls.Add(sub);

        optPanel = new Panel { Location = new Point(40, 160), Size = new Size(540, 120), BackColor = Color.Transparent };
        var lbl = new Label { Text = "Installationsordner", ForeColor = Pal.Muted, AutoSize = true, Location = new Point(0, 0), BackColor = Color.Transparent };
        dirBox = new TextBox { Text = Cfg.DefaultDir, Location = new Point(0, 24), Width = 430, BackColor = Pal.Surface, ForeColor = Pal.Text, BorderStyle = BorderStyle.FixedSingle };
        browse = new Button { Text = "Ändern...", Location = new Point(440, 22), Size = new Size(100, 28), FlatStyle = FlatStyle.Flat, BackColor = Pal.Raised, ForeColor = Pal.Text, Cursor = Cursors.Hand };
        browse.FlatAppearance.BorderSize = 0;
        browse.Click += delegate
        {
            using (var d = new FolderBrowserDialog())
            {
                d.SelectedPath = Path.GetDirectoryName(dirBox.Text);
                if (d.ShowDialog(this) == DialogResult.OK) dirBox.Text = Path.Combine(d.SelectedPath, Path.GetFileName(Cfg.DefaultDir));
            }
        };
        chkDesk = new CheckBox { Text = "Verknüpfung auf dem Desktop", Checked = true, AutoSize = true, Location = new Point(0, 66), FlatStyle = FlatStyle.Flat, ForeColor = Pal.Text, BackColor = Pal.Bg };
        chkStart = new CheckBox { Text = "Nach der Installation starten", Checked = true, AutoSize = true, Location = new Point(0, 92), FlatStyle = FlatStyle.Flat, ForeColor = Pal.Text, BackColor = Pal.Bg };
        optPanel.Controls.AddRange(new Control[] { lbl, dirBox, browse, chkDesk, chkStart });
        Controls.Add(optPanel);
        if (uninstall)
        {
            optPanel.Visible = false;
            var info = new Label { Text = "Das Programm und seine Verknüpfungen werden entfernt.\nDeine installierten Spiele und Programme bleiben erhalten.", ForeColor = Pal.Muted, AutoSize = true, Location = new Point(40, 175) };
            Controls.Add(info);
        }

        bar = new Bar { Location = new Point(40, 300), Size = new Size(540, 8), Visible = false };
        status = new Label { Location = new Point(40, 316), Size = new Size(540, 22), ForeColor = Pal.Muted, BackColor = Color.Transparent };
        Controls.Add(bar); Controls.Add(status);

        go = new FancyButton { Text = uninstall ? "Entfernen" : "Installieren", Location = new Point(400, 340), Size = new Size(180, 44) };
        cancel = new FancyButton { Text = "Abbrechen", Primary = false, Location = new Point(270, 340), Size = new Size(120, 44) };
        go.Click += delegate { if (done) { Close(); return; } Run(); };
        cancel.Click += delegate { Close(); };
        Controls.Add(go); Controls.Add(cancel);
        Shown += delegate { ActiveControl = go; dirBox.SelectionLength = 0; };
    }

    protected override void OnHandleCreated(EventArgs e)
    {
        base.OnHandleCreated(e);
        int v = 1; Native.DwmSetWindowAttribute(Handle, 20, ref v, 4);
        int c = Pal.Bg.R | (Pal.Bg.G << 8) | (Pal.Bg.B << 16); Native.DwmSetWindowAttribute(Handle, 35, ref c, 4);
    }

    protected override void OnPaint(PaintEventArgs e)
    {
        var g = e.Graphics; g.SmoothingMode = SmoothingMode.AntiAlias;
        // Leuchtender Hintergrund-Verlauf oben
        using (var glow = new GraphicsPath())
        {
            glow.AddEllipse(-120, -220, 560, 420);
            using (var pb = new PathGradientBrush(glow)) { pb.CenterColor = Color.FromArgb(70, Pal.A2); pb.SurroundColors = new[] { Color.FromArgb(0, Pal.A2) }; g.FillPath(pb, glow); }
        }
        using (var glow = new GraphicsPath())
        {
            glow.AddEllipse(300, -260, 520, 420);
            using (var pb = new PathGradientBrush(glow)) { pb.CenterColor = Color.FromArgb(60, Pal.A1); pb.SurroundColors = new[] { Color.FromArgb(0, Pal.A1) }; g.FillPath(pb, glow); }
        }
        // Logo
        var r = new Rectangle(40, 40, 76, 76);
        using (var p = Pal.Round(r, 20)) using (var b = new LinearGradientBrush(r, Pal.A1, Pal.A2, 45f)) g.FillPath(b, p);
        TextRenderer.DrawText(g, "B", new Font("Segoe UI Black", 30f), r, Color.White, TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter);
        base.OnPaint(e);
    }

    // Ohne Fenster installieren/entfernen (für Tests und Skripte)
    public void RunSilent() { if (uninstall) DoUninstall(); else DoInstall(Cfg.DefaultDir, true); }

    void SetStatus(string t, int pct)
    {
        if (InvokeRequired) { BeginInvoke(new Action(() => SetStatus(t, pct))); return; }
        status.Text = t; if (pct >= 0) bar.Value = pct;
    }

    void Run()
    {
        go.Enabled = false; cancel.Enabled = false; optPanel.Enabled = false; bar.Visible = true;
        string dir = dirBox.Text.Trim();
        bool desk = chkDesk.Checked;
        var t = new Thread(() =>
        {
            string err = null;
            try { if (uninstall) DoUninstall(); else DoInstall(dir, desk); }
            catch (Exception ex) { err = ex.Message; }
            BeginInvoke(new Action(() => Finish(err, dir)));
        });
        t.IsBackground = true; t.Start();
    }

    void Finish(string err, string dir)
    {
        if (err != null)
        {
            status.ForeColor = Pal.Bad; status.Text = "Fehler: " + err;
            go.Enabled = true; cancel.Enabled = true; optPanel.Enabled = true; return;
        }
        done = true; bar.Value = 100;
        status.ForeColor = Pal.Good;
        status.Text = uninstall ? "Entfernt." : "Fertig installiert!";
        go.Text = "Schließen"; go.Enabled = true;
        if (!uninstall && chkStart.Checked)
        {
            try { Process.Start(new ProcessStartInfo(Path.Combine(dir, Cfg.Exe)) { WorkingDirectory = dir }); } catch { }
            Close();
        }
    }

    // ---------------------------------------------------------------- Installieren
    void DoInstall(string dir, bool desk)
    {
        SetStatus("Beende laufende Instanz...", 5);
        KillRunning(dir);
        Directory.CreateDirectory(dir);
        SetStatus("Kopiere Dateien...", 15);
        using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("payload.zip"))
        using (var zip = new ZipArchive(s, ZipArchiveMode.Read))
        {
            int i = 0, n = zip.Entries.Count;
            foreach (var en in zip.Entries)
            {
                string target = Path.GetFullPath(Path.Combine(dir, en.FullName));
                if (!target.StartsWith(Path.GetFullPath(dir), StringComparison.OrdinalIgnoreCase)) continue;
                if (string.IsNullOrEmpty(en.Name)) { Directory.CreateDirectory(target); continue; }
                Directory.CreateDirectory(Path.GetDirectoryName(target));
                en.ExtractToFile(target, true);
                i++; SetStatus("Kopiere " + en.FullName, 15 + 60 * i / Math.Max(1, n));
            }
        }
        // Setup selbst als Deinstallationsprogramm ablegen
        string uninst = Path.Combine(dir, "uninstall.exe");
        try { File.Copy(Application.ExecutablePath, uninst, true); } catch { }

        SetStatus("Lege Verknüpfungen an...", 80);
        string exe = Path.Combine(dir, Cfg.Exe);
        string menu = Environment.GetFolderPath(Cfg.Machine ? Environment.SpecialFolder.CommonPrograms : Environment.SpecialFolder.Programs);
        Shortcut(Path.Combine(menu, Cfg.Name + ".lnk"), exe, dir);
        string deskLnk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Cfg.Name + ".lnk");
        if (desk) Shortcut(deskLnk, exe, dir);

        SetStatus("Trage das Programm in Windows ein...", 90);
        string ver = "2.0.0";
        try { ver = File.ReadAllText(Path.Combine(dir, @"app\version.txt")).Trim(); } catch { }
        using (var k = Cfg.Root.CreateSubKey(Cfg.UninstKey + Cfg.Key))
        {
            k.SetValue("DisplayName", Cfg.Name);
            k.SetValue("DisplayVersion", ver);
            k.SetValue("Publisher", "Blip Tools");
            k.SetValue("DisplayIcon", exe);
            k.SetValue("InstallLocation", dir);
            k.SetValue("UninstallString", "\"" + uninst + "\" /uninstall");
            k.SetValue("NoModify", 1, RegistryValueKind.DWord);
            k.SetValue("NoRepair", 1, RegistryValueKind.DWord);
        }
        SetStatus("Fertig", 100);
    }

    // ---------------------------------------------------------------- Entfernen
    void DoUninstall()
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\');
        using (var k = Cfg.Root.OpenSubKey(Cfg.UninstKey + Cfg.Key))
            if (k != null && k.GetValue("InstallLocation") != null) dir = (string)k.GetValue("InstallLocation");
        SetStatus("Beende laufende Instanz...", 10);
        KillRunning(dir);
        SetStatus("Entferne Verknüpfungen...", 30);
        string menu = Environment.GetFolderPath(Cfg.Machine ? Environment.SpecialFolder.CommonPrograms : Environment.SpecialFolder.Programs);
        TryDelete(Path.Combine(menu, Cfg.Name + ".lnk"));
        TryDelete(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory), Cfg.Name + ".lnk"));
        SetStatus("Entferne Dateien...", 60);
        foreach (string sub in new[] { "app" }) { try { Directory.Delete(Path.Combine(dir, sub), true); } catch { } }
        foreach (string f in Directory.GetFiles(dir)) { if (!f.EndsWith("uninstall.exe", StringComparison.OrdinalIgnoreCase)) TryDelete(f); }
        try { Cfg.Root.DeleteSubKeyTree(Cfg.UninstKey + Cfg.Key, false); } catch { }
        // uninstall.exe und Ordner nach dem Beenden löschen
        Process.Start(new ProcessStartInfo("cmd.exe", "/c timeout /t 2 /nobreak >nul & rd /s /q \"" + dir + "\"") { CreateNoWindow = true, UseShellExecute = false });
        SetStatus("Fertig", 100);
    }

    static void TryDelete(string f) { try { if (File.Exists(f)) File.Delete(f); } catch { } }

    static void KillRunning(string dir)
    {
        // PowerShell-Prozesse, die ein Skript aus diesem Ordner ausführen, beenden
        try
        {
            string script = Path.Combine(dir, "app").ToLowerInvariant();
            foreach (var p in Process.GetProcessesByName("powershell"))
            {
                try
                {
                    using (var s = new System.Management.ManagementObjectSearcher("SELECT CommandLine FROM Win32_Process WHERE ProcessId=" + p.Id))
                        foreach (System.Management.ManagementObject o in s.Get())
                        {
                            string cl = (o["CommandLine"] as string ?? "").ToLowerInvariant();
                            if (cl.Contains(script)) { p.Kill(); p.WaitForExit(3000); }
                        }
                }
                catch { }
            }
        }
        catch { }
    }

    static void Shortcut(string lnk, string target, string workDir)
    {
        Type t = Type.GetTypeFromProgID("WScript.Shell");
        object sh = Activator.CreateInstance(t);
        object sc = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, sh, new object[] { lnk });
        Type st = sc.GetType();
        st.InvokeMember("TargetPath", BindingFlags.SetProperty, null, sc, new object[] { target });
        st.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, sc, new object[] { workDir });
        st.InvokeMember("IconLocation", BindingFlags.SetProperty, null, sc, new object[] { target + ",0" });
        st.InvokeMember("Save", BindingFlags.InvokeMethod, null, sc, null);
    }
}

static class Program
{
    [STAThread]
    static void Main(string[] args)
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        bool uninstall = false, silent = false;
        foreach (string a in args) { if (a.Equals("/uninstall", StringComparison.OrdinalIgnoreCase)) uninstall = true; if (a.Equals("/silent", StringComparison.OrdinalIgnoreCase)) silent = true; }
        if (silent) { try { new SetupForm(uninstall).RunSilent(); } catch (Exception ex) { Console.Error.WriteLine(ex.Message); Environment.Exit(1); } return; }
        if (uninstall)
        {
            // Aus dem Installationsordner heraus kann sich die EXE nicht selbst löschen -> Kopie in TEMP starten
            string self = Application.ExecutablePath;
            if (!self.StartsWith(Path.GetTempPath(), StringComparison.OrdinalIgnoreCase))
            {
                string tmp = Path.Combine(Path.GetTempPath(), Cfg.Key + "-uninstall.exe");
                File.Copy(self, tmp, true);
                Process.Start(new ProcessStartInfo(tmp, "/uninstall \"/dir=" + AppDomain.CurrentDomain.BaseDirectory.TrimEnd('\\') + "\""));
                return;
            }
        }
        Application.Run(new SetupForm(uninstall));
    }
}
