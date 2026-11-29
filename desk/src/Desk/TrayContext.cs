using System.Diagnostics;
using Deck.Core;

namespace Desk;

/// The only UI: a tray icon and its menu. Nothing pops up unless asked.
public sealed class TrayContext : ApplicationContext
{
    readonly NotifyIcon _icon;

    public TrayContext(PairingStore pairing, string? adbPath)
    {
        var menu = new ContextMenuStrip();
        menu.Items.Add("Pair a device", null, (_, _) =>
        {
            var code = pairing.Open();
            _icon!.ShowBalloonTip(15_000, $"Pairing code {code}", $"Type {code} on the phone. It works for 2 minutes.", ToolTipIcon.Info);
        });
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
