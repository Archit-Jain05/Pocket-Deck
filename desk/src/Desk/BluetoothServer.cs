using Deck.Core;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Devices.Radios;
using Windows.Networking.Sockets;
using Windows.Storage.Streams;

namespace Desk;

/// The "PocketDesk" RFCOMM service, for a phone paired with this laptop in
/// Bluetooth settings. Pairing with Desk itself still needs the tray code.
public sealed class BluetoothServer(Hub hub) : IDisposable
{
    public static readonly Guid ServiceUuid = Guid.Parse("6f1a8f2e-3b7c-4d5a-9e21-5c7b0d4e8a13");
    RfcommServiceProvider? _provider;
    StreamSocketListener? _listener;
    int _next;
    readonly SemaphoreSlim _restart = new(0, 1);
    string _why = "";

    /// <summary>The service is advertising, so a paired phone can connect.</summary>
    public bool Up => _provider is not null;

    /// <summary>Takes the service down and puts it up again (the refresh button).</summary>
    public void Restart()
    {
        try { _restart.Release(); } catch (SemaphoreFullException) { } // one is already waiting
    }

    /// <summary>Keeps the service up: tries again every 5 s while there's no radio or it failed, and starts
    /// it afresh after the radio was off or the laptop slept, either of which leaves it silently dead.</summary>
    public async Task RunAsync(CancellationToken ct)
    {
        var asked = false;
        var slept = false;
        while (!ct.IsCancellationRequested)
        {
            try
            {
                var on = await RadioOnAsync();
                if (Up && (!on || slept || asked))
                {
                    Log(!on ? "Bluetooth: off" : slept ? "Bluetooth: restarting after sleep" : "Bluetooth: restarting");
                    Dispose();
                }
                if (!Up && on) await StartAsync();
                // Only the wait is timed: starting the service itself can take 30 s or more.
                var waited = System.Diagnostics.Stopwatch.StartNew();
                asked = await _restart.WaitAsync(TimeSpan.FromSeconds(5), ct);
                slept = waited.Elapsed > TimeSpan.FromSeconds(30); // a 5 s wait that took longer: the laptop was asleep
            }
            catch (OperationCanceledException) { return; }
            catch (Exception e) // one bad turn must not end the watch
            {
                Log($"Bluetooth: {e.Message.Trim()}");
                await Task.Delay(TimeSpan.FromSeconds(5), CancellationToken.None);
            }
        }
    }

    /// <summary>True when unsure, so that starting the service decides.</summary>
    static async Task<bool> RadioOnAsync()
    {
        var radio = (await Radio.GetRadiosAsync()).FirstOrDefault(r => r.Kind == RadioKind.Bluetooth);
        return radio is null || radio.State == RadioState.On;
    }

    // the same failure every 5 s is logged once
    void Log(string line)
    {
        if (line == _why) return;
        _why = line;
        DeskLog.Line(line);
    }

    /// False when there's no Bluetooth radio, or it's off.
    public async Task<bool> StartAsync()
    {
        try
        {
            _provider = await RfcommServiceProvider.CreateAsync(RfcommServiceId.FromUuid(ServiceUuid));
            _listener = new StreamSocketListener();
            _listener.ConnectionReceived += (_, e) => Serve(e.Socket);
            await _listener.BindServiceNameAsync(_provider.ServiceId.AsString(), SocketProtectionLevel.BluetoothEncryptionAllowNullAuthentication);

            // SDP service name (attribute 0x100): a UTF-8 string with an 8-bit length.
            var name = new DataWriter { UnicodeEncoding = UnicodeEncoding.Utf8 };
            name.WriteByte((4 << 3) | 5);
            name.WriteByte((byte)"PocketDesk".Length);
            name.WriteString("PocketDesk");
            _provider.SdpRawAttributes.Add(0x100, name.DetachBuffer());

            _provider.StartAdvertising(_listener, radioDiscoverable: true);
            Log("Bluetooth: the PocketDesk service is up");
            return true;
        }
        catch (Exception e)
        {
            Log($"Bluetooth: couldn't start (0x{e.HResult:X8} {e.Message.Trim()})");
            Dispose();
            return false;
        }
    }

    void Serve(StreamSocket socket)
    {
        DeskLog.Line("Bluetooth: a phone connected");
        var stream = new Duplex(socket.InputStream.AsStreamForRead(0), socket.OutputStream.AsStreamForWrite(0), socket);
        var id = $"bt-{Interlocked.Increment(ref _next)}";
        _ = new StreamConnection(id, stream).RunAsync(hub).ContinueWith(_ => DeskLog.Line($"Bluetooth: {id} closed"), TaskScheduler.Default);
    }

    public void Dispose()
    {
        try { _provider?.StopAdvertising(); } catch (Exception) { }
        _listener?.Dispose();
        (_provider, _listener) = (null, null);
    }

    /// The socket's two halves as one Stream, for StreamConnection.
    sealed class Duplex(Stream input, Stream output, IDisposable socket) : Stream
    {
        public override int Read(byte[] buffer, int offset, int count) => input.Read(buffer, offset, count);
        public override ValueTask<int> ReadAsync(Memory<byte> buffer, CancellationToken ct = default) => input.ReadAsync(buffer, ct);
        public override void Write(byte[] buffer, int offset, int count) => output.Write(buffer, offset, count);
        public override ValueTask WriteAsync(ReadOnlyMemory<byte> buffer, CancellationToken ct = default) => output.WriteAsync(buffer, ct);
        public override void Flush() => output.Flush();
        public override Task FlushAsync(CancellationToken ct) => output.FlushAsync(ct);
        public override bool CanRead => true;
        public override bool CanWrite => true;
        public override bool CanSeek => false;
        public override long Length => throw new NotSupportedException();
        public override long Position { get => throw new NotSupportedException(); set => throw new NotSupportedException(); }
        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();

        protected override void Dispose(bool disposing)
        {
            if (disposing)
            {
                input.Dispose();
                output.Dispose();
                socket.Dispose();
            }
            base.Dispose(disposing);
        }
    }
}
