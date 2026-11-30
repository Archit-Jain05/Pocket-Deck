namespace Deck.Core;

public static class AdbDevices
{
    /// Serials from `adb devices` output whose state is `device` (ready).
    public static IReadOnlyList<string> ParseSerials(string output) =>
        [.. Lines(output).Select(l => l.Split('\t')).Where(p => p.Length == 2 && p[1].Trim() == "device").Select(p => p[0].Trim())];

    /// True if `adb reverse --list` output has tcp:port forwarded to tcp:port.
    public static bool HasReverse(string listOutput, int port) =>
        Lines(listOutput).Any(l => l.Split(' ', StringSplitOptions.RemoveEmptyEntries) is [.., var from, var to]
                                   && from == $"tcp:{port}" && to == $"tcp:{port}");

    /// `adb track-devices` output: device lists, each a 4-hex-digit length then
    /// the list. The ready serials of every complete list, and what's left
    /// over for next time. \r (added by Windows) isn't counted in the length.
    public static (IReadOnlyList<IReadOnlyList<string>> Lists, string Left) ParseTrack(string buffer)
    {
        var lists = new List<IReadOnlyList<string>>();
        var text = buffer.Replace("\r", "");
        var at = 0;
        while (text.Length - at >= 4 && int.TryParse(text.AsSpan(at, 4), System.Globalization.NumberStyles.HexNumber, null, out var length)
               && text.Length - at - 4 >= length)
        {
            lists.Add(ParseSerials(text.Substring(at + 4, length)));
            at += 4 + length;
        }
        return (lists, text[at..]);
    }

    static IEnumerable<string> Lines(string s) => s.Split('\n').Select(l => l.TrimEnd('\r'));
}
