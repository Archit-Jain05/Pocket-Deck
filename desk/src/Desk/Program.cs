using Deck.Core;

namespace Desk;

static class Program
{
    [STAThread]
    static void Main()
    {
        using var single = new Mutex(true, @"Local\PocketDeckDesk", out var first);
        if (!first) return;

        ApplicationConfiguration.Initialize();
        var settings = Settings.Load();
        var pairing = new PairingStore(Path.Combine(Settings.Folder, "paired.json"), TimeProvider.System);
        var hub = new Hub(pairing, new Handler(), Environment.MachineName);

        var tcp = new TcpServer(hub);
        tcp.Start();
        var adbPath = AdbReverse.Find(settings.AdbPath);
        using var adb = adbPath is null ? null : new AdbReverse(adbPath);
        adb?.Start();

        Application.Run(new TrayContext(pairing, adbPath));
        tcp.Stop();
    }
}
