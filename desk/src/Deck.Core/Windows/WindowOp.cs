namespace Deck.Core;

public static class WindowOp
{
    /// What a tap does: toggle minimises the window in front, and brings any other to the front.
    public static string Decide(string op, bool isForeground, bool isMinimised) => op switch
    {
        "toggle" => isForeground && !isMinimised ? "minimise" : "front",
        "front" or "minimise" or "close" => op,
        _ when SnapLayout.IsSnap(op) => op,
        _ => throw new ArgumentException($"Unknown window op: {op}", nameof(op)),
    };

    /// Only a window (or one of a terminal's tabs, if [tab] is given) the
    /// laptop listed, and that still exists.
    public static bool ShouldApply(long hwnd, int? tab, IReadOnlyList<WinItem> lastList, bool isWindow) =>
        isWindow && lastList.Any(w => w.Hwnd == hwnd && (tab is null || w.Tab == tab));
}
