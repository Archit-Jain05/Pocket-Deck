using System.Diagnostics;
using Deck.Core;

namespace Deck.Windows;

/// Runs Intel PresentMon (console build, 2.x flags) hidden against one
/// process and turns its CSV into FPS. Needs Desk elevated. Without the exe,
/// FPS is always null.
public sealed class PresentMonRunner(string exePath) : IDisposable
{
    const string Session = "PocketDeck"; // fixed, so a crash's leftover session is stopped next time
    readonly Lock _gate = new();
    Process? _process;
    FpsMeter? _meter;

    bool Available => exePath.Length > 0 && File.Exists(exePath);

    public void Watch(int pid)
    {
        Stop();
        if (!Available) return;
        var meter = new FpsMeter(TimeProvider.System);
        var p = Start(redirect: true, "--process_id", pid.ToString(), "--output_stdout", "--no_console_stats",
            "--session_name", Session, "--stop_existing_session", "--terminate_on_proc_exit");
        if (p is null) return;
        lock (_gate) (_process, _meter) = (p, meter);
        _ = Task.Run(() => ReadAsync(p, meter));
    }

    public double? Fps()
    {
        lock (_gate) return _meter?.Fps();
    }

    /// The slowest frame of the last second in ms, null whenever FPS is.
    public double? WorstFrameMs()
    {
        lock (_gate) return _meter?.WorstMs();
    }

    public void Stop()
    {
        Process? p;
        lock (_gate)
        {
            (p, _process, _meter) = (_process, null, null);
        }
        if (p is null) return;
        try { if (!p.HasExited) p.Kill(entireProcessTree: true); }
        catch (Exception) { } // already gone
        p.Dispose();
        // A killed PresentMon can leave its ETW session running; end it.
        try { Start(redirect: false, "--terminate_existing_session", "--session_name", Session)?.WaitForExit(5000); }
        catch (Exception) { }
    }

    Process? Start(bool redirect, params string[] args)
    {
        var psi = new ProcessStartInfo(exePath) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = redirect };
        foreach (var a in args) psi.ArgumentList.Add(a);
        return Process.Start(psi);
    }

    static async Task ReadAsync(Process p, FpsMeter meter)
    {
        try
        {
            var column = -1;
            while (await p.StandardOutput.ReadLineAsync() is { } line)
            {
                if (column < 0) column = PresentMonCsv.FrameColumn(line); // skip anything before the header
                else if (PresentMonCsv.FrameMs(line, column) is { } ms) meter.Add(ms);
            }
        }
        catch (Exception)
        {
            // the process was stopped
        }
    }

    public void Dispose() => Stop();
}
