using System.Runtime.InteropServices;
using System.Text;

namespace Deck.Core;

/// Splits a byte stream into UTF-8 lines on '\n', dropping a trailing '\r'.
public sealed class LineFramer
{
    public const int MaxLine = 1_048_576;
    readonly List<byte> _buf = [];

    public IReadOnlyList<string> Push(ReadOnlySpan<byte> chunk)
    {
        var lines = new List<string>();
        while (true)
        {
            var nl = chunk.IndexOf((byte)'\n');
            var part = nl < 0 ? chunk : chunk[..nl];
            if (_buf.Count + part.Length > MaxLine) throw new ProtocolException("Line longer than 1 MiB.");
            _buf.AddRange(part);
            if (nl < 0) return lines;

            var line = CollectionsMarshal.AsSpan(_buf);
            if (line.Length > 0 && line[^1] == '\r') line = line[..^1];
            lines.Add(Encoding.UTF8.GetString(line));
            _buf.Clear();
            chunk = chunk[(nl + 1)..];
        }
    }
}
