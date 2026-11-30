namespace Deck.Core;

public static class WindowOrder
{
    /// Windows' own list is front-to-back, so switching or minimising
    /// reshuffles it. Tiles keep the place they had; new windows go at the
    /// end (in Windows' order); closed ones drop out. Each item's state
    /// (title, active, minimised) is the fresh one.
    public static IReadOnlyList<WinItem> Keep(IReadOnlyList<WinItem> shown, IReadOnlyList<WinItem> fresh)
    {
        var byHandle = fresh.ToDictionary(w => w.Hwnd);
        var kept = shown.Where(w => byHandle.ContainsKey(w.Hwnd)).Select(w => byHandle[w.Hwnd]);
        var known = shown.Select(w => w.Hwnd).ToHashSet();
        return [.. kept, .. fresh.Where(w => !known.Contains(w.Hwnd))];
    }
}
