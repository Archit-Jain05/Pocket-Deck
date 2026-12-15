using Deck.Core;
using Deck.Windows;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;

namespace Desk;

static class Program
{
    [STAThread]
    static void Main()
    {
        using var single = new Mutex(true, @"Local\PocketDeskDesk", out var first);
        using var openedAgain = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\PocketDeskDeskOpenedAgain");
        if (!first)
        {
            openedAgain.Set(); // the running Desk says where it is
            return;
        }

        var settings = Settings.Load();
        var pairing = new PairingStore(Path.Combine(Settings.Folder, "paired.json"), TimeProvider.System);
        var icons = new IconCache();
        using var volume = Volume.TryOpen();
        using var mouse = new Mouse();
        using var media = new MediaWatch();
        var system = new SystemScreen(new WindowsControls());
        var buds = new BudsScreen(new BudsSource());
        var terminalTabs = new WindowsTerminalTabs();
        var handler = new Handler(new WindowEnumerator(icons, terminalTabs), new WindowCommands(terminalTabs), icons, new StartMenuScanner(), volume, mouse, system, buds) { NowPlaying = media };
        var hub = new Hub(pairing, handler, Environment.MachineName);
        if (volume is not null) volume.Changed += (level, muted) => _ = hub.BroadcastAsync(new VolumeState(level, muted));
        // A new cover goes out just before the state that names it, so no phone has to ask.
        var sending = Task.CompletedTask;
        string? coverSent = null;
        media.Changed += state => sending = sending.ContinueWith(async _ =>
        {
            if (state.Art is { } key && key != coverSent && media.Art(key) is { } cover)
            {
                coverSent = key;
                await hub.BroadcastAsync(cover);
            }
            await hub.BroadcastAsync(state);
        }, TaskScheduler.Default).Unwrap();
        _ = Task.Run(media.StartAsync);
        using var stop = new CancellationTokenSource();
        handler.Widgets = new WidgetService(new PulseSources(), hub.IsOpen, TimeProvider.System);
        _ = handler.Widgets.RunAsync(stop.Token);
        _ = handler.WatchWindowsAsync(hub, stop.Token);
        _ = Task.Run(() => buds.RunAsync(stop.Token)); // its reads wait on Bluetooth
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
        _ = Task.Run(() => bluetooth.RunAsync(stop.Token)); // no radio: it keeps looking

        var desk = new DeskHost(pairing, games, hub, bluetooth, adbPath is not null);
        WinRT.ComWrappersSupport.InitializeComWrappers();
        Application.Start(_ =>
        {
            SynchronizationContext.SetSynchronizationContext(new DispatcherQueueSynchronizationContext(DispatcherQueue.GetForCurrentThread()));
            new App(desk, openedAgain);
        });
        stop.Cancel();
        tcp.Stop();
    }
}
