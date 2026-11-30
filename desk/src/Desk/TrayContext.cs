using System.Diagnostics;
using System.Reflection;
using Deck.Core;
using Icon = System.Drawing.Icon;

namespace Desk;

/// The only UI: a tray icon and its menu. Nothing pops up unless asked.
public sealed class TrayContext : ApplicationContext
{
    readonly NotifyIcon _icon;
    readonly RegisteredWaitHandle _openedAgainWait;
    PairingWindow? _pairingWindow;

    public TrayContext(PairingStore pairing, GameWatch games, string? adbPath, EventWaitHandle openedAgain)
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add("Pair a device", null, (_, _) =>
        {
            // One window at a time, keeping its code; a new one gets a fresh code.
            if (_pairingWindow is null || _pairingWindow.IsDisposed) _pairingWindow = new PairingWindow(pairing, pairing.Open());
            _pairingWindow.Show();
            _pairingWindow.Activate();
        });
        var isGame = new ToolStripMenuItem("This is a game", null, (_, _) => games.Mark(isGame: true));
        var notGame = new ToolStripMenuItem("Not a game", null, (_, _) => games.Mark(isGame: false));
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add(isGame);
        menu.Items.Add(notGame);
        menu.Opening += (_, _) =>
        {
            // The app that was in front before the tray was clicked.
            var exe = games.LastForegroundExe;
            isGame.Text = exe is null ? "This is a game" : $"{exe} is a game";
            notGame.Text = exe is null ? "Not a game" : $"{exe} is not a game";
            isGame.Enabled = notGame.Enabled = exe is not null;
        };
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Open settings folder", null, (_, _) =>
            Process.Start(new ProcessStartInfo("explorer.exe", $"\"{Settings.Folder}\"") { UseShellExecute = false }));
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("Quit", null, (_, _) => ExitThread());

        _icon = new NotifyIcon
        {
            Icon = DeckIcon(),
            Text = adbPath is null ? "PocketDeck (adb not found: USB off)" : "PocketDeck",
            ContextMenuStrip = menu,
            Visible = true,
        };
        // A left click opens the menu too (NotifyIcon only does that for a right click).
        _icon.MouseUp += (_, e) =>
        {
            if (e.Button == MouseButtons.Left)
                typeof(NotifyIcon).GetMethod("ShowContextMenu", BindingFlags.Instance | BindingFlags.NonPublic)?.Invoke(_icon, null);
        };

        // Opening Desk while it runs: there's no window, so say where it is.
        var ui = SynchronizationContext.Current ?? new WindowsFormsSynchronizationContext();
        // A message box rather than a balloon: Windows drops tray balloons on this build.
        _openedAgainWait = ThreadPool.RegisterWaitForSingleObject(openedAgain, (_, _) => ui.Post(_ =>
        {
            using var owner = new Form { TopMost = true, ShowInTaskbar = false };
            MessageBox.Show(owner, "PocketDeck is already running. It has no window: it's the four-key PocketDeck icon in the tray (maybe behind the ^ arrow). Click it to pair a device or quit.",
                "PocketDeck", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }, null), null, Timeout.Infinite, executeOnlyOnce: false);
    }

    /// The PocketDeck mark (desk.ico, the phone app's icon too), at the tray's size for this screen.
    static Icon DeckIcon()
    {
        using var ico = typeof(TrayContext).Assembly.GetManifestResourceStream("Desk.desk.ico")!;
        return new Icon(ico, SystemInformation.SmallIconSize);
    }

    protected override void ExitThreadCore()
    {
        _openedAgainWait.Unregister(null);
        _icon.Visible = false;
        _icon.Dispose();
        base.ExitThreadCore();
    }
}
