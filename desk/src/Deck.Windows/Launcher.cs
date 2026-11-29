using System.Diagnostics;
using Deck.Core;

namespace Deck.Windows;

public static class Launcher
{
    /// Opens a catalogue entry through explorer.exe, which hands it to the
    /// running shell, so the app starts as the signed-in user and not
    /// elevated like Desk.
    public static void Start(AppEntry app)
    {
        var psi = new ProcessStartInfo("explorer.exe") { UseShellExecute = false };
        psi.ArgumentList.Add(app.Path);
        Process.Start(psi)?.Dispose();
    }
}
