using Deck.Core;
using Deck.Windows;
using IconMsg = Deck.Core.Icon;
using KeysMsg = Deck.Core.Keys;
using WindowsMsg = Deck.Core.Windows;

namespace Desk;

/// Commands from paired devices.
public sealed class Handler(WindowEnumerator windows, WindowCommands windowCommands, IconCache icons, StartMenuScanner startMenu, Volume? volume, Mouse mouse, SystemScreen system, BudsScreen buds) : ICommandHandler
{
    /// The window list as last sent to the phones. Commands may only name these.
    public volatile IReadOnlyList<WinItem> LastWindows = [];

    /// The game being played, if any: a phone that connects mid-game hears about it.
    public volatile Game? CurrentGame;

    /// What's playing on the laptop.
    public MediaWatch? NowPlaying { get; init; }
    /// The widget pages (AI limits, batteries, To Do).
    public WidgetService? Widgets;

    IReadOnlyList<AppEntry> _apps = [];
    WorkflowRunner? _workflows;
    WorkflowRunner Workflows => _workflows ??= new(new WorkflowDesk(windows, windowCommands, icons), () => Catalogue(rescan: false), Settings.ReadCommands);
    DateTime _scannedAt = DateTime.MinValue;

    public async Task OnCommandAsync(IConnection from, Msg m)
    {
        switch (m)
        {
            case CommandsGet:
                await Workflows.SendCommandsAsync(from);
                break;

            case Workflow flow:
                _ = Workflows.RunAsync(from, flow.Steps); // takes seconds: don't hold up this phone's other taps
                break;

            case SystemSub or SystemCmd:
                await system.OnAsync(from, m);
                break;

            case BudsSub or BudsCmd:
                await buds.OnAsync(from, m);
                break;

            case WidgetMsg widget when Widgets is not null:
                await Widgets.OnCommandAsync(from, widget);
                break;

            case AppsGet:
                await from.SendAsync(new Apps([.. Catalogue(rescan: true).Select(a => new AppItem(a.Id, a.Name, icons.KeyFor(a.Path)))]));
                break;

            case Launch l:
                if (AppCatalog.Find(Catalogue(rescan: false), l.Id) is not { } app)
                {
                    await from.SendAsync(new Error("That app isn't on the laptop's list any more."));
                    break;
                }
                var maximise = LaunchMatch.ShouldMaximise(app.Path);
                var before = windows.List().Select(w => w.Hwnd).ToHashSet();
                try { Launcher.Start(app, maximise); }
                catch (Exception) { await from.SendAsync(new Error($"Couldn't start {app.Name}.")); break; }
                if (maximise) _ = MaximiseWhenItOpensAsync(app, before);
                break;

            case WindowCmd w:
                bool applied;
                try { applied = windowCommands.Apply(w.Hwnd, w.Op, w.Tab, LastWindows); }
                catch (ArgumentException) { await from.SendAsync(new Error("That window action isn't supported.")); break; }
                // A stale handle: the phone's list is out of date, so send it a fresh one.
                if (!applied) await from.SendAsync(new WindowsMsg(WindowOrder.Keep(LastWindows, windows.List())));
                break;

            case IconGet g when NowPlaying?.Art(g.Key) is { } art:
                await from.SendAsync(art);
                break;

            case MediaSeek s when NowPlaying is not null:
                await NowPlaying.SeekAsync(s.Position);
                break;

            case IconGet g when icons.Png(g.Key) is { } png:
                await from.SendAsync(new IconMsg(g.Key, png));
                break;

            case MouseCmd mc:
                if (MouseRule.Check(mc) is { } move) mouse.Apply(move);
                break;

            case KeysMsg k:
                IReadOnlyList<ushort> vks;
                try { vks = KeyCombo.Parse(k.Combo); }
                catch (FormatException) { await from.SendAsync(new Error("That shortcut isn't valid.")); break; }
                if (LockScreen.Showing) LockScreen.Press(vks);
                else Input.Press(vks);
                break;

            case Media md:
                try { Input.Media(md.Op); }
                catch (ArgumentException) { await from.SendAsync(new Error("That media key isn't supported.")); }
                break;

            case VolumeCmd v when volume is null:
                await from.SendAsync(new Error("There's no sound device to control."));
                break;

            case VolumeCmd v:
                try { volume.Apply(v.Op, v.Level); } // the Changed event tells every phone
                catch (ArgumentException) { await from.SendAsync(new Error("That volume action isn't supported.")); }
                break;
        }
    }

    /// Pinned apps open maximised. Many do on their own (they were asked);
    /// for those that restore their own size, or Store apps, this watches for
    /// the app's new window for up to 10 s and maximises it.
    async Task MaximiseWhenItOpensAsync(AppEntry app, HashSet<long> before)
    {
        try
        {
            var (exe, appId) = Launcher.Identity(app);
            for (var tick = 1; tick <= 40; tick++)
            {
                await Task.Delay(250);
                var list = windows.List();
                var fresh = list.Where(w => !before.Contains(w.Hwnd)).ToList();
                // Guessing waits out splash screens (3 s), or just 1 s when there's nothing to wait for.
                var guessAfter = exe is null && appId is null ? 4 : 12;
                if (LaunchMatch.Pick(exe, appId, fresh, icons.AppIdOf, mayGuess: tick >= guessAfter) is not { } window) continue;
                windowCommands.Apply(window.Hwnd, "maximise", null, list);
                return;
            }
        }
        catch (Exception)
        {
            // the app or its window went away: nothing to maximise
        }
    }

    /// The Start-menu catalogue, rescanned on request at most every 30 s.
    IReadOnlyList<AppEntry> Catalogue(bool rescan)
    {
        if (_apps.Count == 0 || (rescan && DateTime.UtcNow - _scannedAt > TimeSpan.FromSeconds(30)))
        {
            _apps = AppCatalog.Build(startMenu.Scan(), StartMenuScanner.UserRoot, StoreApps.List());
            _scannedAt = DateTime.UtcNow;
        }
        return _apps;
    }

    public async Task OnPairedAsync(IConnection c)
    {
        await c.SendAsync(new WindowsMsg(LastWindows));
        if (volume is not null) await c.SendAsync(new VolumeState(volume.Level, volume.Muted));
        if (CurrentGame is { } game) await c.SendAsync(game);
        if (NowPlaying is null) return;
        var playing = NowPlaying.Current;
        if (playing.Art is { } key && NowPlaying.Art(key) is { } cover) await c.SendAsync(cover);
        await c.SendAsync(playing);
    }

    /// Every 500 ms, sends the window list to every phone if it changed.
    public async Task WatchWindowsAsync(Hub hub, CancellationToken ct)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMilliseconds(500));
        while (await timer.WaitForNextTickAsync(ct))
        {
            try
            {
                var list = WindowOrder.Keep(LastWindows, windows.List());
                if (list.SequenceEqual(LastWindows)) continue;
                LastWindows = list;
                await hub.BroadcastAsync(new WindowsMsg(list));
            }
            catch (Exception)
            {
                // one bad tick (a window vanishing mid-read) must not stop the watch
            }
        }
    }
}
