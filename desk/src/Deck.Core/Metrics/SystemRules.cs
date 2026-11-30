namespace Deck.Core;

public static class CoreInstances
{
    /// "Processor Information" instances are "group,number", plus totals:
    /// the logical processors only, in number order.
    public static IReadOnlyList<string> Order(IEnumerable<string> instances) =>
        [.. instances
            .Select(name => (name, parts: name.Split(',')))
            .Where(i => i.parts.Length == 2 && int.TryParse(i.parts[0], out _) && int.TryParse(i.parts[1], out _))
            .OrderBy(i => int.Parse(i.parts[0])).ThenBy(i => int.Parse(i.parts[1]))
            .Select(i => i.name)];
}

public static class BatteryRules
{
    /// Null when nothing says there's a battery. [rateMw] is positive charging,
    /// negative draining; [percent] and [secondsLeft] are Windows' own figures,
    /// used where the battery's don't reach.
    public static BatteryItem? From(bool plugged, int? rateMw, int? remainingMwh, int? fullMwh, double? percent, int? secondsLeft)
    {
        if (remainingMwh is { } r && fullMwh is > 0) percent = Math.Clamp(100.0 * r / fullMwh.Value, 0, 100);
        if (percent is null) return null;
        double? hours = (rateMw, remainingMwh, fullMwh) switch
        {
            (> 0, { } left, { } full) when full > left => (full - left) / (double)rateMw.Value,
            (< 0, { } left, _) => left / (double)-rateMw.Value,
            _ => null,
        };
        var minutes = hours is { } h ? (int?)Math.Round(h * 60)
            : !plugged && secondsLeft is > 0 ? secondsLeft / 60 : null;
        return new BatteryItem(percent.Value, rateMw > 0, plugged, rateMw / 1000.0, minutes);
    }
}
