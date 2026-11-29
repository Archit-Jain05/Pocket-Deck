using System.Diagnostics;
using Deck.Core;

namespace Desk;

/// Every 3 s, makes sure each ready adb device forwards tcp:47321 back to
/// this laptop. Remembers nothing, so a replugged cable or a restarted adb
/// server gets the forward back on the next tick.
public sealed class AdbReverse(string adbPath) : IDisposable
{
    const int Port = TcpServer.Port;
    readonly CancellationTokenSource _cts = new();

    public void Start() => _ = LoopAsync(_cts.Token);

    public void Dispose() => _cts.Cancel();

    async Task LoopAsync(CancellationToken ct)
    {
        using var timer = new PeriodicTimer(TimeSpan.FromSeconds(3));
        do
        {
            try
            {
                // Started on its own, unredirected: a server spawned by a redirected
                // `adb devices` would inherit the pipe and hang the read.
                await RunAsync(ct, redirect: false, "start-server");
                foreach (var serial in AdbDevices.ParseSerials(await RunAsync(ct, redirect: true, "devices")))
                    if (!AdbDevices.HasReverse(await RunAsync(ct, redirect: true, "-s", serial, "reverse", "--list"), Port))
                        await RunAsync(ct, redirect: true, "-s", serial, "reverse", $"tcp:{Port}", $"tcp:{Port}");
            }
            catch (Exception e) when (e is not OperationCanceledException || !ct.IsCancellationRequested)
            {
                // adb missing, slow or failing: try again next tick.
            }
        } while (await timer.WaitForNextTickAsync(ct));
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
