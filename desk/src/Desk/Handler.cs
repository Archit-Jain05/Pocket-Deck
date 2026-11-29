using Deck.Core;
using Deck.Windows;
using IconMsg = Deck.Core.Icon;
using WindowsMsg = Deck.Core.Windows;

namespace Desk;

/// Commands from paired devices.
public sealed class Handler(WindowEnumerator windows, WindowCommands windowCommands, IconCache icons) : ICommandHandler
{
    /// The window list as last sent to the phones. Commands may only name these.
    public volatile IReadOnlyList<WinItem> LastWindows = [];

    public async Task OnCommandAsync(IConnection from, Msg m)
    {
        switch (m)
        {
            case AppsGet:
                await from.SendAsync(new Apps([]));
                break;

            case WindowCmd w:
                bool applied;
                try { applied = windowCommands.Apply(w.Hwnd, w.Op, LastWindows); }
                catch (ArgumentException) { await from.SendAsync(new Error("That window action isn't supported.")); break; }
                // A stale handle: the phone's list is out of date, so send it a fresh one.
                if (!applied) await from.SendAsync(new WindowsMsg(windows.List()));
                break;

            case IconGet g when icons.Png(g.Key) is { } png:
                await from.SendAsync(new IconMsg(g.Key, png));
                break;
        }
    }

    public Task OnPairedAsync(IConnection c) => c.SendAsync(new WindowsMsg(LastWindows));

    /// Every 500 ms, sends the window list to every phone if it changed.
    public async Task WatchWindowsAsync(Hub hub, CancellationToken ct)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromMilliseconds(500));
        while (await timer.WaitForNextTickAsync(ct))
        {
            try
            {
                var list = windows.List();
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
