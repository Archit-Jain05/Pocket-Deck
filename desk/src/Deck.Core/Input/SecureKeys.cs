namespace Deck.Core;

/// What Desk and the lock screen helper say to each other: one key press per message,
/// a count and then that many Windows key codes. Keys only, on purpose.
public static class SecureKeys
{
    public const string Pipe = "PocketDeskSecureKeys";
    public const int MaxKeys = 8;

    public static byte[] Encode(IReadOnlyList<ushort> vks) =>
        vks.Count is 0 or > MaxKeys || vks.Any(k => k is 0 or > 254) ? [] : [(byte)vks.Count, .. vks.Select(k => (byte)k)];

    /// Null for anything that isn't a well formed press.
    public static ushort[]? Read(Stream from)
    {
        var count = from.ReadByte();
        if (count is < 1 or > MaxKeys) return null;
        var vks = new ushort[count];
        for (var i = 0; i < count; i++)
        {
            var k = from.ReadByte();
            if (k is < 1 or > 254) return null;
            vks[i] = (ushort)k;
        }
        return vks;
    }
}
