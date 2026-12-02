namespace Deck.Core;

/// One tab of a terminal window, in order.
public sealed record TabInfo(string Name, bool Selected);

public static class TerminalTabs
{
    /// A terminal with several tabs is listed as a tile per tab, so each can be
    /// picked, snapped or closed on its own. One tab (or none that could be read) stays the window.
    public static IReadOnlyList<WinItem> Expand(WinItem window, IReadOnlyList<TabInfo> tabs) =>
        tabs.Count < 2
            ? [window]
            : [.. tabs.Select((t, i) => window with { Title = t.Name, Active = window.Active && t.Selected, Tab = i })];
}
