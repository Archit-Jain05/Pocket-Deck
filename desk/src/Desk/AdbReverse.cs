using System.Diagnostics;
using Deck.Core;

namespace Desk;

/// Makes sure each ready adb device forwards tcp:47321 back to this laptop.
/// One long-lived `adb track-devices` reports the device list whenever it
/// changes (a cable plugged in, wireless debugging reconnecting), so nothing
/// runs while nothing changes; every 30 s the current devices are checked
/// again in case a forward was removed by hand. A restarted adb server ends
/// the stream, and it starts again 3 s later.
public sealed class AdbReverse(string adbPath) : IDisposable
{
    const int Port = TcpServer.Port;
    static readonly TimeSpan Recheck = TimeSpan.FromSeconds(30);
    readonly CancellationTokenSource _cts = new();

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
            foreach (var serial in devices)
                if (!AdbDevices.HasReverse(await RunAsync(ct, redirect: true, "-s", serial, "reverse", "--list"), Port))
                    await RunAsync(ct, redirect: true, "-s", serial, "reverse", $"tcp:{Port}", $"tcp:{Port}");
        }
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
