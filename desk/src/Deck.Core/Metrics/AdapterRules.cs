using System.Text.RegularExpressions;

namespace Deck.Core;

/// Which network interfaces are adapters of their own. Windows also lists every
/// filter driver stacked on one ("WiFi-QoS Packet Scheduler-0000"), with the
/// same byte counters, so counting those counts the traffic many times over.
public static partial class AdapterRules
{
    public static bool IsAdapter(string name) => !Filter().IsMatch(name);

    [GeneratedRegex(@"-\d{4}$")]
    private static partial Regex Filter();
}
