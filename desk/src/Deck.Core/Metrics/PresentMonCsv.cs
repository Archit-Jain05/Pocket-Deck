using System.Globalization;

namespace Deck.Core;

/// PresentMon's CSV: 1.x has msBetweenPresents, 2.x FrameTime (both in ms).
public static class PresentMonCsv
{
    /// The frame-time column's index in the header, or -1.
    public static int FrameColumn(string header)
    {
        var names = header.Split(',').Select(n => n.Trim()).ToList();
        var i = names.FindIndex(n => n.Equals("msBetweenPresents", StringComparison.OrdinalIgnoreCase));
        return i >= 0 ? i : names.FindIndex(n => n.Equals("FrameTime", StringComparison.OrdinalIgnoreCase));
    }

    /// The frame time in ms, or null for a blank, "NA", text or missing field.
    public static double? FrameMs(string line, int column)
    {
        if (column < 0) return null;
        var fields = line.Split(',');
        return column < fields.Length && double.TryParse(fields[column], NumberStyles.Float, CultureInfo.InvariantCulture, out var ms) && ms > 0
            ? ms
            : null;
    }
}
