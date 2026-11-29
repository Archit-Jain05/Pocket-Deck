using System.Diagnostics;
using Deck.Core;

namespace Desk;

/// The only UI: a tray icon and its menu. Nothing pops up unless asked.
public sealed class TrayContext : ApplicationContext
{
    readonly NotifyIcon _icon;

    public TrayContext(PairingStore pairing, GameWatch games, string? adbPath)
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add("Pair a device", null, (_, _) =>
        {
            var code = pairing.Open();
            _icon!.ShowBalloonTip(15_000, $"Pairing code {code}", $"Type {code} on the phone. It works for 2 minutes.", ToolTipIcon.Info);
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
            Icon = SystemIcons.Application,
            Text = adbPath is null ? "PocketDeck (adb not found: USB off)" : "PocketDeck",
            ContextMenuStrip = menu,
            Visible = true,
        };
    }

    protected override void ExitThreadCore()
    {
        _icon.Visible = false;
        _icon.Dispose();
        base.ExitThreadCore();
    }
}
