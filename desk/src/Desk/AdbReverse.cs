using System.Diagnostics;
using Deck.Core;

namespace Desk;

/// Makes sure each ready adb device forwards tcp:47321 back to this laptop.
/// One long-lived `adb track-devices` reports the device list whenever it
/// changes (a cable plugged in, wireless debugging reconnecting), so nothing
/// runs while nothing changes; every 30 s the current devices are checked
/// again in case a forward was removed by hand. A restarted adb server ends
/// the stream, and it starts again 3 s later.
///
/// Wireless debugging doesn't come back by itself after a sleep, a Wi-Fi change
/// or the phone turning it off and on, so each check also reconnects it for a
/// phone this laptop has been connected to before (and only those).
public sealed class AdbReverse(string adbPath) : IDisposable
{
    const int Port = TcpServer.Port;
    static readonly TimeSpan Recheck = TimeSpan.FromSeconds(15);
    static readonly string PhonesFile = Path.Combine(Settings.Folder, "phones.txt");
    readonly CancellationTokenSource _cts = new();
    readonly HashSet<string> _known = LoadKnown();
    readonly HashSet<string> _asked = []; // wireless addresses whose serial was looked up

    public void Start() => _ = LoopAsync(_cts.Token);

    public void Dispose() => _cts.Cancel();

    async Task LoopAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try
            {
                // Started on its own, unredirected: a server spawned by a redirected
                // adb call would inherit the pipe and hang the read.
                await RunAsync(ct, redirect: false, "start-server");
                await TrackAsync(ct);
            }
            catch (Exception e) when (e is not OperationCanceledException || !ct.IsCancellationRequested)
            {
                // adb missing, or its server restarted: start over below.
            }
            await Task.Delay(TimeSpan.FromSeconds(3), ct);
        }
    }

    async Task TrackAsync(CancellationToken ct)
    {
        var psi = new ProcessStartInfo(adbPath) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true };
        psi.ArgumentList.Add("track-devices");
        using var track = Process.Start(psi)!;
        using var stop = ct.Register(() => { try { track.Kill(); } catch (Exception) { } });

        IReadOnlyList<string> devices = [];
        var buffer = "";
        var chunk = new char[1024];
        var read = track.StandardOutput.ReadAsync(chunk.AsMemory(), ct).AsTask();
        while (true)
        {
            var recheck = Task.Delay(Recheck, ct);
            if (await Task.WhenAny(read, recheck) == read)
            {
                var n = await read;
                if (n == 0) return; // the adb server went away
                (var lists, buffer) = AdbDevices.ParseTrack(buffer + new string(chunk, 0, n));
                if (lists.Count > 0) devices = lists[^1];
                read = track.StandardOutput.ReadAsync(chunk.AsMemory(), ct).AsTask();
            }
            await Remember(devices, ct);
            foreach (var address in AdbDevices.ToConnect(await RunAsync(ct, redirect: true, "mdns", "services"), _known, devices))
                await RunAsync(ct, redirect: true, "connect", address); // the device list then changes, and is tracked as usual
            foreach (var serial in devices)
                if (!AdbDevices.HasReverse(await RunAsync(ct, redirect: true, "-s", serial, "reverse", "--list"), Port))
                    await RunAsync(ct, redirect: true, "-s", serial, "reverse", $"tcp:{Port}", $"tcp:{Port}");
        }
    }

    /// Notes the serial of every phone that gets connected, so it can be found again.
    async Task Remember(IReadOnlyList<string> devices, CancellationToken ct)
    {
        foreach (var device in devices)
        {
            var serial = device;
            if (!AdbDevices.IsPhoneSerial(serial))
            {
                if (!_asked.Add(device)) continue;
                serial = (await RunAsync(ct, redirect: true, "-s", device, "shell", "getprop", "ro.serialno")).Trim();
            }
            if (AdbDevices.IsPhoneSerial(serial) && _known.Add(serial))
            {
                try
                {
                    Directory.CreateDirectory(Settings.Folder);
                    File.WriteAllLines(PhonesFile, _known);
                }
                catch (IOException) { }
            }
        }
    }

    static HashSet<string> LoadKnown()
    {
        try { return File.Exists(PhonesFile) ? [.. File.ReadAllLines(PhonesFile).Select(l => l.Trim()).Where(AdbDevices.IsPhoneSerial)] : []; }
        catch (IOException) { return []; }
    }

    async Task<string> RunAsync(CancellationToken ct, bool redirect, params string[] args)
    {
        var psi = new ProcessStartInfo(adbPath) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = redirect };
        foreach (var a in args) psi.ArgumentList.Add(a);
        using var p = Process.Start(psi)!;
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromSeconds(10));
        try
        {
            var output = redirect ? await p.StandardOutput.ReadToEndAsync(timeout.Token) : "";
            await p.WaitForExitAsync(timeout.Token);
            return output;
        }
        catch (OperationCanceledException)
        {
            p.Kill(entireProcessTree: true);
            throw;
        }
    }

    /// The configured path, else adb.exe on PATH, else the Android SDK's default place.
    public static string? Find(string configured)
    {
        if (File.Exists(configured)) return configured;
        foreach (var dir in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(Path.PathSeparator))
        {
            var candidate = Path.Combine(dir.Trim(), "adb.exe");
            if (dir.Length > 0 && File.Exists(candidate)) return candidate;
        }
        var sdk = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "Android", "Sdk", "platform-tools", "adb.exe");
        return File.Exists(sdk) ? sdk : null;
    }
}
