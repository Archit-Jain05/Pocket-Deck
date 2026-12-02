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

    /// `adb mdns services` output: the phones offering wireless debugging, as
    /// (serial, address). The instance name is "adb-SERIAL-suffix".
    public static IReadOnlyList<(string Serial, string Endpoint)> ParseMdns(string output) =>
        [.. Lines(output).Select(l => l.Split('\t')).Where(p => p.Length == 3 && p[1].Trim() == "_adb-tls-connect._tcp")
            .Select(p => (Serial: SerialOfInstance(p[0].Trim()), Endpoint: p[2].Trim())).Where(p => p.Serial.Length > 0)];

    static string SerialOfInstance(string name) =>
        name.StartsWith("adb-") && name.LastIndexOf('-') is var last && last > 4 ? name[4..last] : "";

    /// The addresses to `adb connect`: wireless debugging offered by a phone
    /// this laptop has used before, that isn't connected already.
    public static IReadOnlyList<string> ToConnect(string mdns, IReadOnlyCollection<string> known, IReadOnlyCollection<string> ready) =>
        [.. ParseMdns(mdns).Where(s => known.Contains(s.Serial) && !ready.Contains(s.Endpoint) && !ready.Contains(s.Serial)).Select(s => s.Endpoint)];

    /// A plugged-in phone's serial names it; a wireless one is listed by address.
    public static bool IsPhoneSerial(string serial) => serial.Length > 0 && serial.All(char.IsAsciiLetterOrDigit) && !serial.StartsWith("emulator", StringComparison.Ordinal);

    static IEnumerable<string> Lines(string s) => s.Split('\n').Select(l => l.TrimEnd('\r'));
}
