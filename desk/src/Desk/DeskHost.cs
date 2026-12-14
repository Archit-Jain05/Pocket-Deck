using System.Diagnostics;
using Deck.Core;

namespace Desk;

/// <summary>What the window and the tray can see and do.</summary>
public sealed class DeskHost(PairingStore pairing, GameWatch games, Hub hub, BluetoothServer bluetooth, bool adbFound)
{
    public PairingStore Pairing => pairing;
    public GameWatch Games => games;
    public bool AdbFound => adbFound;
    public bool BluetoothUp => bluetooth.Up;
    public int Phones => hub.Phones;

    /// <summary>Drops every phone and puts the Bluetooth service up afresh; the phones reconnect by themselves.</summary>
    public void Refresh()
    {
        DeskLog.Line("Refresh connection");
        hub.DisconnectAll();
        bluetooth.Restart();
    }

    public void OpenSettingsFolder() =>
        Process.Start(new ProcessStartInfo("explorer.exe", $"\"{Settings.Folder}\"") { UseShellExecute = false });
}
