using System.Text.RegularExpressions;

namespace Deck.Core;

/// The battery tiles as the desktop widget orders them: the laptop first, then
/// devices in the order they connected, eight at most.
public sealed partial class BatteryList
{
    const int Cells = 8;

    readonly List<string> _order = [];

    // PulseTemps: "name|level|kind|charging;..."
    [GeneratedRegex(@"^(.*?)\|(\d{1,3})\|([a-z]+)\|([01])$")]
    private static partial Regex Entry();

    public Batteries Read(IWidgetSources source)
    {
        var raw = source.PulseRunning ? source.Read("Devices") : null;
        var devices = new Dictionary<string, DeviceBattery>();
        foreach (var entry in (raw ?? "").Split(';'))
        {
            if (Entry().Match(entry) is { Success: true } m)
                devices[m.Groups[1].Value] = new(m.Groups[1].Value, Math.Min(int.Parse(m.Groups[2].Value), 100), m.Groups[3].Value, m.Groups[4].Value == "1");
        }
        _order.RemoveAll(name => !devices.ContainsKey(name));
        _order.AddRange(devices.Keys.Where(name => !_order.Contains(name)).ToList());

        var (level, onAc) = source.LaptopBattery();
        return new Batteries(raw is not null,
            [new DeviceBattery("This laptop", level, "laptop", onAc), .. _order.Take(Cells - 1).Select(name => devices[name])]);
    }
}
