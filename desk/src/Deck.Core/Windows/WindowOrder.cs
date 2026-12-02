namespace Deck.Core;

public static class WindowOrder
{
    /// Windows' own list is front-to-back, so switching or minimising
    /// reshuffles it. Tiles keep the place they had; new windows go at the
    /// end (in Windows' order); closed ones drop out. Each item's state
    /// (title, active, minimised) is the fresh one.
    public static IReadOnlyList<WinItem> Keep(IReadOnlyList<WinItem> shown, IReadOnlyList<WinItem> fresh)
    {
        // A terminal's tabs are tiles of one window: each is told apart by its place in it.
        var byHandle = fresh.ToDictionary(w => (w.Hwnd, w.Tab));
        var kept = shown.Where(w => byHandle.ContainsKey((w.Hwnd, w.Tab))).Select(w => byHandle[(w.Hwnd, w.Tab)]);
        var known = shown.Select(w => (w.Hwnd, w.Tab)).ToHashSet();
        return [.. kept, .. fresh.Where(w => !known.Contains((w.Hwnd, w.Tab)))];
    }
}
