using System.Net;
using System.Net.Sockets;
using Deck.Core;

namespace Desk;

/// Loopback only: the phone reaches it through `adb reverse`.
public sealed class TcpServer(Hub hub)
{
    public const int Port = 47321;
    readonly TcpListener _listener = new(IPAddress.Loopback, Port);
    int _next;

    public void Start()
    {
        _listener.Start();
        _ = AcceptLoopAsync();
    }

    public void Stop() => _listener.Stop();

    async Task AcceptLoopAsync()
    {
        while (true)
        {
            TcpClient client;
            try { client = await _listener.AcceptTcpClientAsync(); }
            catch (Exception) { return; } // stopped
            client.NoDelay = true;
            _ = new StreamConnection($"tcp-{Interlocked.Increment(ref _next)}", client.GetStream()).RunAsync(hub);
        }
    }
}
