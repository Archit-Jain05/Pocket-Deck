using Deck.Core;
using Deck.Windows;

namespace Desk;

/// Once a second: is a game on (start or stop PresentMon, tell the phones),
/// and `stats` while a phone is watching or a game is on.
public sealed class GameWatch(Hub hub, Handler handler, ForegroundProbe probe, PresentMonRunner presentMon, Settings settings) : IDisposable
{
    static readonly TimeSpan KeepMetrics = TimeSpan.FromMinutes(1);

    // The metrics libraries (NVML, LibreHardwareMonitor, performance counters)
    // load only when stats or the GPU are needed, and go after a minute unused.
    MetricsSampler? _metrics;
    DateTime _metricsUsed;

    MetricsSampler Metrics()
    {
        _metricsUsed = DateTime.UtcNow;
        return _metrics ??= new MetricsSampler();
    }

    void ReleaseIdleMetrics()
    {
        if (_metrics is null || DateTime.UtcNow - _metricsUsed < KeepMetrics) return;
        _metrics.Dispose();
        _metrics = null;
    }

    public void Dispose() => _metrics?.Dispose();

    // Never what the user means by "this": the shell, which owns the taskbar the tray menu opens from, and Desk.
    static readonly HashSet<string> Shell = new(StringComparer.OrdinalIgnoreCase)
    {
        "explorer.exe", "Desk.exe", "ShellExperienceHost.exe", "StartMenuExperienceHost.exe", "SearchHost.exe",
    };

    readonly Lock _gate = new();
    readonly GameDetector _detector = new(RulesFrom(settings));

    /// The last app in front that wasn't the shell: what the tray's "is a game" items act on.
    public string? LastForegroundExe { get; private set; }

    static GameRules RulesFrom(Settings s) => new(
        GameLibraries.Folders(),
        new HashSet<string>(s.AlwaysGames, StringComparer.OrdinalIgnoreCase),
        new HashSet<string>(GameRules.DefaultNever.Concat(s.NeverGames), StringComparer.OrdinalIgnoreCase));

    /// "This is a game" (true) or "Not a game" (false) for LastForegroundExe.
    public void Mark(bool isGame)
    {
        if (LastForegroundExe is not { } exe) return;
        lock (_gate)
        {
            settings.AlwaysGames.RemoveAll(e => e.Equals(exe, StringComparison.OrdinalIgnoreCase));
            settings.NeverGames.RemoveAll(e => e.Equals(exe, StringComparison.OrdinalIgnoreCase));
            (isGame ? settings.AlwaysGames : settings.NeverGames).Add(exe);
            settings.Save();
            _detector.Rules = RulesFrom(settings);
        }
    }

    public async Task RunAsync(CancellationToken ct)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        var statsIdle = true;
        while (await timer.WaitForNextTickAsync(ct))
        {
            try
            {
                var sample = probe.Sample(() => Metrics().GpuLoad(), handler.CurrentGame?.Pid);
                var exe = Path.GetFileName(sample.ForegroundExePath);
                if (exe.Length > 0 && !Shell.Contains(exe)) LastForegroundExe = exe;

                GameEvent? e;
                lock (_gate) e = _detector.Sample(sample);
                if (e is not null)
                {
                    var game = new Game(e.State, e.Name, e.Pid);
                    if (e.State == "started") presentMon.Watch(e.Pid);
                    else presentMon.Stop();
                    handler.CurrentGame = e.State == "started" ? game : null;
                    await hub.BroadcastAsync(game);
                }

                // Measured whenever a phone is connected, so the graphs have a past; sent only when wanted.
                if (!hub.AnyPaired && handler.CurrentGame is null)
                {
                    statsIdle = true;
                    ReleaseIdleMetrics();
                    continue;
                }
                var metrics = Metrics();
                if (statsIdle) metrics.Restart();
                statsIdle = false;
                var stats = metrics.Sample(presentMon.Fps());
                hub.Remember(stats);
                if (hub.Subscribers == 0 && handler.CurrentGame is null)
                {
                    metrics.DropDetails();
                    continue;
                }
                await hub.BroadcastAsync(stats);
                // The rest is only worth reading for a phone that asked.
                if (hub.Subscribers > 0) await hub.BroadcastAsync(metrics.Details(presentMon.WorstFrameMs()));
                else metrics.DropDetails();
            }
            catch (Exception)
            {
                // one bad second (a process vanishing mid-read) must not stop the watch
            }
        }
    }
}
