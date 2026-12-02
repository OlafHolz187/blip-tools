// Startet das eigentliche Programm (app\*.ps1) unsichtbar mit PowerShell.
// Wird von Build.ps1 zweimal kompiliert: mit /define:RECV (Empfänger) oder /define:ADMIN.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

#if RECV
[assembly: AssemblyTitle("Blip Empfänger")]
[assembly: AssemblyProduct("Blip Empfänger")]
#else
[assembly: AssemblyTitle("Blip Admin")]
[assembly: AssemblyProduct("Blip Admin")]
#endif
[assembly: AssemblyVersion("2.0.0.0")]

static class Launcher
{
#if RECV
    const string Script = "BlipEmpfaenger.ps1";
#else
    const string Script = "BlipAdmin.ps1";
#endif

    [STAThread]
    static void Main(string[] args)
    {
        string dir = AppDomain.CurrentDomain.BaseDirectory;
        string script = Path.Combine(Path.Combine(dir, "app"), Script);
        if (!File.Exists(script))
        {
            MessageBox.Show("Programmdatei fehlt:\n" + script + "\n\nBitte neu installieren.", "Blip", MessageBoxButtons.OK, MessageBoxIcon.Error);
            return;
        }
        string extra = "";
        foreach (string a in args) extra += " \"" + a.Replace("\"", "") + "\"";
        string ps = Path.Combine(Environment.SystemDirectory, @"WindowsPowerShell\v1.0\powershell.exe");
        var psi = new ProcessStartInfo(ps, "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + script + "\"" + extra);
        psi.UseShellExecute = false;
        psi.CreateNoWindow = true;
        psi.WorkingDirectory = dir;
        Process.Start(psi);
    }
}
