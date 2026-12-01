using Deck.Core;
using Deck.Windows;

namespace Desk;

static class Program
{
    [STAThread]
    static void Main()
    {
        using var single = new Mutex(true, @"Local\PocketDeckDesk", out var first);
        using var openedAgain = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\PocketDeckDeskOpenedAgain");
        if (!first)
        {
            openedAgain.Set(); // the running Desk says where it is
            return;
        }

        ApplicationConfiguration.Initialize();
        var settings = Settings.Load();
        var pairing = new PairingStore(Path.Combine(Settings.Folder, "paired.json"), TimeProvider.System);
        var icons = new IconCache();
        using var volume = Volume.TryOpen();
        using var mouse = new Mouse();
        using var media = new MediaWatch();
        var system = new SystemScreen(new WindowsControls());
        var handler = new Handler(new WindowEnumerator(icons), new WindowCommands(), icons, new StartMenuScanner(), volume, mouse, system) { NowPlaying = media };
        var hub = new Hub(pairing, handler, Environment.MachineName);
        if (volume is not null) volume.Changed += (level, muted) => _ = hub.BroadcastAsync(new VolumeState(level, muted));
        media.Changed += state => _ = hub.BroadcastAsync(state);
        _ = Task.Run(media.StartAsync);
        using var stop = new CancellationTokenSource();
        handler.Widgets = new WidgetService(new PulseSources(Settings.ReadClaudeProjects), hub.IsOpen, TimeProvider.System);
        _ = handler.Widgets.RunAsync(stop.Token);
        _ = handler.WatchWindowsAsync(hub, stop.Token);
        _ = Task.Run(() => system.RunAsync(stop.Token)); // off the UI thread: its reads can block
        using var presentMon = new PresentMonRunner(settings.PresentMonPath);
        using var games = new GameWatch(hub, handler, new ForegroundProbe(), presentMon, settings);
        _ = games.RunAsync(stop.Token);

        var tcp = new TcpServer(hub);
        tcp.Start();
        var adbPath = AdbReverse.Find(settings.AdbPath);
        using var adb = adbPath is null ? null : new AdbReverse(adbPath);
        adb?.Start();
        using var bluetooth = new BluetoothServer(hub);
        _ = Task.Run(bluetooth.StartAsync); // no radio: Bluetooth just stays off

        Application.Run(new TrayContext(pairing, games, adbPath, openedAgain));
        stop.Cancel();
        tcp.Stop();
    }
}
