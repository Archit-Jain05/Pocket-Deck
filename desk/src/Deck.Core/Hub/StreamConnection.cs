using System.Text;

namespace Deck.Core;

/// One client over any byte stream (TCP socket, RFCOMM socket).
public sealed class StreamConnection(string id, Stream stream) : IConnection
{
    readonly SemaphoreSlim _write = new(1, 1);

    public string Id => id;

    public async Task SendAsync(Msg m)
    {
        var bytes = Encoding.UTF8.GetBytes(Protocol.Serialize(m) + "\n");
        await _write.WaitAsync();
        try
        {
            await stream.WriteAsync(bytes);
            await stream.FlushAsync();
        }
        finally { _write.Release(); }
    }

    public void Close() => stream.Dispose();

    /// Feeds lines to the hub until the stream ends, fails or breaks the
    /// protocol; then the hub forgets this client and the stream is closed.
    public async Task RunAsync(Hub hub)
    {
        var framer = new LineFramer();
        var buf = new byte[16 * 1024];
        try
        {
            int n;
            while ((n = await stream.ReadAsync(buf)) > 0)
                foreach (var line in framer.Push(buf.AsSpan(0, n)))
                    await hub.OnLineAsync(this, line);
        }
        catch (Exception)
        {
            // Dropped link, protocol error or a failed reply: this client is done.
        }
        finally
        {
            hub.OnClosed(this);
            Close();
        }
    }
}
