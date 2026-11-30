using System.Diagnostics;
using System.Drawing.Drawing2D;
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
            MessageBox.Show(owner, "PocketDeck is already running. It has no window: it's the blue four-tile icon in the tray (maybe behind the ^ arrow). Click it to pair a device or quit.",
                "PocketDeck", MessageBoxButtons.OK, MessageBoxIcon.Information);
        }, null), null, Timeout.Infinite, executeOnlyOnce: false);
    }

    /// A blue rounded square with four white tiles: a deck.
    static Icon DeckIcon()
    {
        using var bmp = new Bitmap(32, 32);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            using var blue = new SolidBrush(Color.FromArgb(0x2F, 0x95, 0xFF));
            g.FillRoundedRectangle(blue, new Rectangle(1, 1, 30, 30), new Size(10, 10));
            for (var x = 0; x < 2; x++)
                for (var y = 0; y < 2; y++)
                    g.FillRoundedRectangle(Brushes.White, new Rectangle(7 + x * 10, 7 + y * 10, 8, 8), new Size(3, 3));
        }
        return Icon.FromHandle(bmp.GetHicon());
    }

    protected override void ExitThreadCore()
    {
        _openedAgainWait.Unregister(null);
        _icon.Visible = false;
        _icon.Dispose();
        base.ExitThreadCore();
    }
}
