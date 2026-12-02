using Deck.Core;
using Windows.Devices.Bluetooth.Rfcomm;
using Windows.Networking.Sockets;
using Windows.Storage.Streams;

namespace Desk;

/// The "PocketDeck" RFCOMM service, for a phone paired with this laptop in
/// Bluetooth settings. Pairing with Desk itself still needs the tray code.
public sealed class BluetoothServer(Hub hub) : IDisposable
{
    public static readonly Guid ServiceUuid = Guid.Parse("6f1a8f2e-3b7c-4d5a-9e21-5c7b0d4e8a13");
    RfcommServiceProvider? _provider;
    StreamSocketListener? _listener;
    int _next;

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
            name.WriteByte((byte)"PocketDeck".Length);
            name.WriteString("PocketDeck");
            _provider.SdpRawAttributes.Add(0x100, name.DetachBuffer());

            _provider.StartAdvertising(_listener, radioDiscoverable: true);
            DeskLog.Line("Bluetooth: the PocketDeck service is up");
            return true;
        }
        catch (Exception e)
        {
            DeskLog.Line($"Bluetooth: couldn't start (0x{e.HResult:X8} {e.Message.Trim()})");
            Dispose();
            return false;
        }
    }

    void Serve(StreamSocket socket)
    {
        DeskLog.Line("Bluetooth: a phone connected");
        var stream = new Duplex(socket.InputStream.AsStreamForRead(0), socket.OutputStream.AsStreamForWrite(0), socket);
        _ = new StreamConnection($"bt-{Interlocked.Increment(ref _next)}", stream).RunAsync(hub);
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
