namespace Deck.Core;

/// A rectangle in screen pixels.
public readonly record struct Box(int X, int Y, int W, int H);

/// Where a snapped window goes, as a share of its screen's work area (the
/// screen minus the taskbar). Halves and thirds split on whole pixels and
/// together fill the screen exactly.
public static class SnapLayout
{
    static readonly HashSet<string> Layouts =
    [
        "left", "right", "top", "bottom", "top-left", "top-right", "bottom-left", "bottom-right",
        "left-third", "center-third", "right-third", "left-two-thirds", "right-two-thirds", "centre", "maximise",
    ];

    public static bool IsSnap(string op) => Layouts.Contains(op);

    /// The target for [layout] in [work]. "maximise" isn't a rectangle (Windows maximises).
    public static Box Rect(string layout, Box work)
    {
        var (x, y, w, h) = work;
        int halfW = w / 2, halfH = h / 2, third = w / 3, twoThirds = w * 2 / 3;
        return layout switch
        {
            "left" => new(x, y, halfW, h),
            "right" => new(x + halfW, y, w - halfW, h),
            "top" => new(x, y, w, halfH),
            "bottom" => new(x, y + halfH, w, h - halfH),
            "top-left" => new(x, y, halfW, halfH),
            "top-right" => new(x + halfW, y, w - halfW, halfH),
            "bottom-left" => new(x, y + halfH, halfW, h - halfH),
            "bottom-right" => new(x + halfW, y + halfH, w - halfW, h - halfH),
            "left-third" => new(x, y, third, h),
            "center-third" => new(x + third, y, twoThirds - third, h),
            "right-third" => new(x + twoThirds, y, w - twoThirds, h),
            "left-two-thirds" => new(x, y, twoThirds, h),
            "right-two-thirds" => new(x + third, y, w - third, h),
            "centre" => Centred(work),
            _ => throw new ArgumentException($"Not a snap rectangle: {layout}", nameof(layout)),
        };
    }

    static Box Centred(Box work)
    {
        var w = (int)Math.Round(work.W * 2 / 3.0);
        var h = (int)Math.Round(work.H * 2 / 3.0);
        return new(work.X + (work.W - w) / 2, work.Y + (work.H - h) / 2, w, h);
    }

    /// Windows 10/11 windows have invisible resize borders: the window rect is
    /// bigger than what you see. Grows [target] by those borders so the
    /// *visible* window lands exactly on it.
    public static Box Adjust(Box target, Box window, Box visible)
    {
        int left = visible.X - window.X, top = visible.Y - window.Y;
        int right = window.X + window.W - (visible.X + visible.W), bottom = window.Y + window.H - (visible.Y + visible.H);
        return new(target.X - left, target.Y - top, target.W + left + right, target.H + top + bottom);
    }
}
