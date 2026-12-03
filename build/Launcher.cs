// Startet das eigentliche Programm (app\*.ps1) mit Windows-PowerShell.
// Wird von Build.ps1 zweimal kompiliert: mit /define:RECV (Empfänger) oder /define:ADMIN.
using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Windows.Forms;

#if RECV
[assembly: AssemblyTitle("HMO Empfänger")]
[assembly: AssemblyDescription("Installiert Programme und Spiele, die Freunde per Blip schicken")]
[assembly: AssemblyProduct("HMO Empfänger")]
#else
[assembly: AssemblyTitle("HMO Admin")]
[assembly: AssemblyDescription("Baut Installationspakete für Freunde")]
[assembly: AssemblyProduct("HMO Admin")]
#endif
[assembly: AssemblyCompany("Blip Tools")]
[assembly: AssemblyCopyright("Blip Tools")]
[assembly: AssemblyVersion("2.0.13.0")]
[assembly: AssemblyFileVersion("2.0.13.0")]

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
            MessageBox.Show("Programmdatei fehlt:\n" + script + "\n\nBitte neu installieren.", "HMO", MessageBoxButtons.OK, MessageBoxIcon.Error);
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
