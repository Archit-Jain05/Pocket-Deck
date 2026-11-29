using Deck.Core;
using Deck.Windows;

namespace Desk;

static class Program
{
    [STAThread]
    static void Main()
    {
        using var single = new Mutex(true, @"Local\PocketDeckDesk", out var first);
        if (!first) return;

        ApplicationConfiguration.Initialize();
        var settings = Settings.Load();
        var pairing = new PairingStore(Path.Combine(Settings.Folder, "paired.json"), TimeProvider.System);
        var icons = new IconCache();
        using var volume = Volume.TryOpen();
        var handler = new Handler(new WindowEnumerator(icons), new WindowCommands(), icons, new StartMenuScanner(), volume);
        var hub = new Hub(pairing, handler, Environment.MachineName);
        if (volume is not null) volume.Changed += (level, muted) => _ = hub.BroadcastAsync(new VolumeState(level, muted));
        using var stop = new CancellationTokenSource();
        _ = handler.WatchWindowsAsync(hub, stop.Token);
        using var metrics = new MetricsSampler();
        _ = SendStatsAsync(hub, metrics, stop.Token);

        var tcp = new TcpServer(hub);
        tcp.Start();
        var adbPath = AdbReverse.Find(settings.AdbPath);
        using var adb = adbPath is null ? null : new AdbReverse(adbPath);
        adb?.Start();

        Application.Run(new TrayContext(pairing, adbPath));
        stop.Cancel();
        tcp.Stop();
    }

    /// Every second, `stats` to the phones, but only while one is watching.
    static async Task SendStatsAsync(Hub hub, MetricsSampler metrics, CancellationToken ct)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(1));
        var idle = true;
        while (await timer.WaitForNextTickAsync(ct))
        {
            if (hub.Subscribers == 0)
            {
                idle = true;
                continue;
            }
            if (idle) metrics.Restart();
            idle = false;
            try { await hub.BroadcastAsync(metrics.Sample(fps: null)); }
            catch (Exception) { } // a failed reading skips one second
        }
    }
}
