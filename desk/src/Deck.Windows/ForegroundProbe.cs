using System.Diagnostics;
using Deck.Core;
using Windows.Win32;
using Windows.Win32.Foundation;
using Windows.Win32.Graphics.Gdi;

namespace Deck.Windows;

/// What's in front right now, for the game detector.
public sealed class ForegroundProbe
{
    /// [gpuLoad] is only called when the window fills its monitor, so an idle
    /// NVIDIA GPU isn't woken every second just to be asked.
    public unsafe GameSample Sample(Func<double?> gpuLoad)
    {
        var fg = PInvoke.GetForegroundWindow();
        uint pid = 0;
        if (!fg.IsNull) _ = PInvoke.GetWindowThreadProcessId(fg, &pid);
        var covers = CoversMonitor(fg);
        return new GameSample(
            DateTimeOffset.UtcNow,
            (int)pid,
            pid == 0 ? "" : WindowEnumerator.ProcessPath(pid),
            covers,
            covers ? gpuLoad() : null,
            RunningPids());
    }

    static unsafe bool CoversMonitor(HWND h)
    {
        if (h.IsNull || !PInvoke.GetWindowRect(h, out var r)) return false;
        var info = new MONITORINFO { cbSize = (uint)sizeof(MONITORINFO) };
        if (!PInvoke.GetMonitorInfo(PInvoke.MonitorFromWindow(h, MONITOR_FROM_FLAGS.MONITOR_DEFAULTTONEAREST), ref info)) return false;
        var m = info.rcMonitor;
        return r.left <= m.left && r.top <= m.top && r.right >= m.right && r.bottom >= m.bottom;
    }

    static HashSet<int> RunningPids()
    {
        var pids = new HashSet<int>();
        foreach (var p in Process.GetProcesses())
        {
            pids.Add(p.Id);
            p.Dispose();
        }
        return pids;
    }
}
