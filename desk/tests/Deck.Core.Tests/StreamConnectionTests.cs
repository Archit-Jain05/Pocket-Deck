using System.Text;

namespace Deck.Core.Tests;

public class StreamConnectionTests
{
    /// Reads from fixed input, records writes.
    sealed class Duplex(byte[] input) : Stream
    {
        readonly MemoryStream _in = new(input);
        public MemoryStream Out { get; } = new();
        public bool Disposed { get; private set; }
        public override int Read(byte[] buffer, int offset, int count) => _in.Read(buffer, offset, count);
        public override void Write(byte[] buffer, int offset, int count) => Out.Write(buffer, offset, count);
        public override void Flush() { }
        protected override void Dispose(bool disposing) { Disposed = true; base.Dispose(disposing); }
        public override bool CanRead => true;
        public override bool CanWrite => true;
        public override bool CanSeek => false;
        public override long Length => throw new NotSupportedException();
        public override long Position { get => throw new NotSupportedException(); set => throw new NotSupportedException(); }
        public override long Seek(long offset, SeekOrigin origin) => throw new NotSupportedException();
        public override void SetLength(long value) => throw new NotSupportedException();
        public string Written => Encoding.UTF8.GetString(Out.ToArray());
    }

    [Fact] public async Task Lines_reach_the_hub_and_replies_end_with_a_newline() {
        var (hub, _, _, _, _) = Make.Hub();
        var s = new Duplex("{\"t\":\"hello\",\"v\":1,\"device\":\"S25\"}\n"u8.ToArray());
        await new StreamConnection("a", s).RunAsync(hub);
        Assert.Equal("{\"t\":\"denied\",\"reason\":\"pair\"}\n", s.Written);
    }

    [Fact] public async Task End_of_stream_closes_and_forgets_the_client() {
        var (hub, pairing, _, _, _) = Make.Hub();
        var s = new Duplex(Encoding.UTF8.GetBytes($"{{\"t\":\"pair\",\"code\":\"{pairing.Open()}\",\"device\":\"S25\"}}\n"));
        await new StreamConnection("a", s).RunAsync(hub);
        Assert.True(s.Disposed);
        var before = s.Out.Length;
        await hub.BroadcastAsync(new Windows([]));
        Assert.Equal(before, s.Out.Length);
    }

    [Fact] public async Task An_oversized_line_closes_the_connection() {
        var (hub, _, _, _, _) = Make.Hub();
        var s = new Duplex(new byte[1_048_577]);
        await new StreamConnection("a", s).RunAsync(hub);
        Assert.True(s.Disposed);
        Assert.Equal(0, s.Out.Length);
    }
}
