namespace Deck.Core.Tests;

public class LineFramerTests
{
    [Fact] public void Framer_joins_split_lines_and_splits_joined_ones() {
        var f = new LineFramer();
        Assert.Empty(f.Push("{\"t\":\"ap"u8));
        Assert.Equal(new[] { "{\"t\":\"apps_get\"}", "{\"t\":\"apps_get\"}" }, f.Push("ps_get\"}\n{\"t\":\"apps_get\"}\n"u8));
    }

    [Fact] public void Framer_drops_a_trailing_carriage_return() =>
        Assert.Equal(new[] { "{\"t\":\"apps_get\"}" }, new LineFramer().Push("{\"t\":\"apps_get\"}\r\n"u8));

    [Fact] public void Framer_keeps_a_character_split_across_chunks() {
        var f = new LineFramer(); var bytes = "\"🎮\"\n"u8.ToArray();
        Assert.Empty(f.Push(bytes.AsSpan(0, 3)));
        Assert.Equal(new[] { "\"🎮\"" }, f.Push(bytes.AsSpan(3)));
    }

    [Fact] public void Framer_rejects_a_line_over_one_mebibyte() =>
        Assert.Throws<ProtocolException>(() => new LineFramer().Push(new byte[1_048_577]).ToList());

    [Fact] public void Framer_accepts_a_line_of_exactly_one_mebibyte() {
        var line = new byte[1_048_577]; Array.Fill(line, (byte)'a'); line[^1] = (byte)'\n';
        Assert.Equal(1_048_576, new LineFramer().Push(line).Single().Length);
    }
}
