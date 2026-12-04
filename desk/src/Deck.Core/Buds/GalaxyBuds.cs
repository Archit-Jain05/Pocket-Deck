namespace Deck.Core;

public sealed record BudsReading(int? Left, int? Right, int? Case, string? LeftPlace, string? RightPlace, int? Equaliser);

/// Galaxy Buds speak a framed protocol over Bluetooth serial: 0xFD, a two-byte
/// header whose low ten bits count what follows up to the end byte (message id,
/// payload, two CRC bytes), the message, 0xDD. The buds send their status as
/// soon as the link opens, so this only listens.
// Read from captures of a Galaxy Buds2, not from a published spec: the battery
// and placement bytes are confirmed against the buds; the case's is not yet.
public static class GalaxyBuds
{
    /// The service the buds' own app talks to.
    public static readonly Guid Service = Guid.Parse("2e73a4ad-332d-41fc-90e2-16bef06523f2");

    const byte Start = 0xFD, End = 0xDD, ExtendedStatus = 0x61;

    /// Takes the complete frames off the front of [buffer], leaving a partial one.
    public static List<byte[]> Frames(List<byte> buffer)
    {
        var frames = new List<byte[]>();
        while (true)
        {
            var at = buffer.IndexOf(Start);
            if (at < 0) { buffer.Clear(); break; }
            buffer.RemoveRange(0, at);
            if (buffer.Count < 3) break;
            var total = 4 + ((buffer[1] | buffer[2] << 8) & 0x3FF);
            if (buffer.Count < total) break;
            if (buffer[total - 1] == End) frames.Add([.. buffer.Take(total)]);
            buffer.RemoveRange(0, buffer[total - 1] == End ? total : 1); // a bad frame: look on from the next byte
        }
        return frames;
    }

    /// The status in a frame; null for any other message.
    public static BudsReading? Parse(byte[] frame)
    {
        if (frame.Length < 4 + 8 + 3 || frame[0] != Start || frame[^1] != End || frame[3] != ExtendedStatus) return null;
        var p = frame.AsSpan(4, frame.Length - 4 - 3); // between the id and the CRC
        return new BudsReading(Percent(p[2]), Percent(p[3]), p[7] is >= 2 and <= 100 ? p[7] : null, Place(p[6] & 0xF), Place(p[6] >> 4), p[9] <= 5 ? p[9] : null);
    }

    /// A message to the buds: 0xFD, the length of what follows, the id and payload,
    /// their CRC-16 (CCITT, low byte first), 0xDD.
    public static byte[] Frame(byte id, params byte[] payload)
    {
        byte[] body = [id, .. payload];
        var crc = Crc(body);
        var length = body.Length + 2;
        return [Start, (byte)(length & 0xFF), (byte)(length >> 8), .. body, (byte)(crc & 0xFF), (byte)(crc >> 8), End];
    }

    /// 0 off, 1 noise cancelling, 2 ambient sound.
    public static byte[] NoiseControl(int mode) => Frame(0x78, (byte)mode);

    /// 0 normal, 1 bass boost, 2 soft, 3 dynamic, 4 clear, 5 treble boost.
    public static byte[] Equaliser(int preset) => Frame(0x86, (byte)preset);

    /// The message for a setting a phone asked for (already checked by BudsScreen.Allowed).
    public static byte[] Command(string op, int value) => op switch
    {
        "equaliser" => Equaliser(value),
        "touch" => TouchControls(value == 1),
        _ => NoiseControl(value),
    };

    /// The buds' touch controls on or off (the message locks the touchpad, so it is the other way round).
    public static byte[] TouchControls(bool on) => Frame(0x90, on ? (byte)0 : (byte)1);

    static ushort Crc(ReadOnlySpan<byte> data)
    {
        ushort crc = 0;
        foreach (var b in data)
        {
            crc ^= (ushort)(b << 8);
            for (var i = 0; i < 8; i++) crc = (ushort)((crc & 0x8000) != 0 ? (crc << 1) ^ 0x1021 : crc << 1);
        }
        return crc;
    }

    static int? Percent(byte b) => b <= 100 ? b : null;

    // The left bud's place is the low nibble, the right's the high one.
    static string? Place(int n) => n switch { 1 => "ear", 2 => "out", 3 => "case", _ => null };
}
