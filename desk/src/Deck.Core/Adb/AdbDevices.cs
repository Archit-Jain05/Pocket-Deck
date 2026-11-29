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

    static IEnumerable<string> Lines(string s) => s.Split('\n').Select(l => l.TrimEnd('\r'));
}
