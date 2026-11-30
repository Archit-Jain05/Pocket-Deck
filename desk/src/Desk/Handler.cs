using Deck.Core;
using Deck.Windows;
using IconMsg = Deck.Core.Icon;
using KeysMsg = Deck.Core.Keys;
using WindowsMsg = Deck.Core.Windows;

namespace Desk;

/// Commands from paired devices.
public sealed class Handler(WindowEnumerator windows, WindowCommands windowCommands, IconCache icons, StartMenuScanner startMenu, Volume? volume) : ICommandHandler
{
    /// The window list as last sent to the phones. Commands may only name these.
    public volatile IReadOnlyList<WinItem> LastWindows = [];

    /// The game being played, if any: a phone that connects mid-game hears about it.
    public volatile Game? CurrentGame;

    IReadOnlyList<AppEntry> _apps = [];
    DateTime _scannedAt = DateTime.MinValue;

    public async Task OnCommandAsync(IConnection from, Msg m)
    {
        switch (m)
        {
            case AppsGet:
                await from.SendAsync(new Apps([.. Catalogue(rescan: true).Select(a => new AppItem(a.Id, a.Name, icons.KeyFor(a.Path)))]));
                break;

            case Launch l:
                if (AppCatalog.Find(Catalogue(rescan: false), l.Id) is not { } app)
                {
                    await from.SendAsync(new Error("That app isn't on the laptop's list any more."));
                    break;
                }
                try { Launcher.Start(app); }
                catch (Exception) { await from.SendAsync(new Error($"Couldn't start {app.Name}.")); }
                break;

            case WindowCmd w:
                bool applied;
                try { applied = windowCommands.Apply(w.Hwnd, w.Op, LastWindows); }
                catch (ArgumentException) { await from.SendAsync(new Error("That window action isn't supported.")); break; }
                // A stale handle: the phone's list is out of date, so send it a fresh one.
                if (!applied) await from.SendAsync(new WindowsMsg(WindowOrder.Keep(LastWindows, windows.List())));
                break;

            case IconGet g when icons.Png(g.Key) is { } png:
                await from.SendAsync(new IconMsg(g.Key, png));
                break;

            case KeysMsg k:
                IReadOnlyList<ushort> vks;
                try { vks = KeyCombo.Parse(k.Combo); }
                catch (FormatException) { await from.SendAsync(new Error("That shortcut isn't valid.")); break; }
                Input.Press(vks);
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
