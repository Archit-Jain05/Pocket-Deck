namespace Deck.Core.Tests;

public class TerminalTabsTests
{
    static WinItem Terminal(bool active = true, bool minimised = false) => new(7, "◐ Gold", "WindowsTerminal.exe", "k", active, minimised);

    [Fact] public void A_terminal_with_one_tab_stays_one_tile() {
        var window = Terminal();
        Assert.Equal([window], TerminalTabs.Expand(window, [new TabInfo("◐ Gold", true)]));
        Assert.Equal([window], TerminalTabs.Expand(window, [])); // tabs that couldn't be read
    }

    [Fact] public void Each_tab_of_a_terminal_is_a_tile_of_its_own() {
        var tiles = TerminalTabs.Expand(Terminal(), [new TabInfo("◐ Gold", false), new TabInfo("PocketDeck", true), new TabInfo("◐ Laptop scripts", false)]);
        Assert.Equal(["◐ Gold", "PocketDeck", "◐ Laptop scripts"], tiles.Select(t => t.Title));
        Assert.Equal([0, 1, 2], tiles.Select(t => t.Tab));
        Assert.All(tiles, t => Assert.Equal((7L, "WindowsTerminal.exe", "k"), (t.Hwnd, t.Exe, t.Icon)));
        Assert.Equal([false, true, false], tiles.Select(t => t.Active)); // the window's tab in front
    }

    [Fact] public void No_tab_is_in_front_while_the_terminal_is_not() {
        var tiles = TerminalTabs.Expand(Terminal(active: false, minimised: true), [new TabInfo("a", true), new TabInfo("b", false)]);
        Assert.All(tiles, t => Assert.False(t.Active));
        Assert.All(tiles, t => Assert.True(t.Minimised));
    }

    [Fact] public void Tab_tiles_keep_their_places_when_one_is_picked() {
        WinItem Tab(int i, bool active = false) => new(7, $"tab{i}", "WindowsTerminal.exe", "k", active, false, i);
        var shown = new[] { Tab(0, active: true), Tab(1), Tab(2) };
        var next = WindowOrder.Keep(shown, [Tab(2, active: true), Tab(0), Tab(1)]);
        Assert.Equal([0, 1, 2], next.Select(t => t.Tab));
        Assert.True(next[2].Active);
        Assert.Equal([0, 1], WindowOrder.Keep(shown, [Tab(0), Tab(1)]).Select(t => t.Tab)); // a closed tab drops out
        Assert.Equal([0, 1, 2, 3], WindowOrder.Keep(shown, [Tab(3), Tab(0), Tab(1), Tab(2)]).Select(t => t.Tab)); // a new one goes last
    }

    [Fact] public void A_tab_is_acted_on_only_if_it_was_listed() {
        WinItem Tab(int i) => new(7, "t", "WindowsTerminal.exe", "k", false, false, i);
        WinItem[] listed = [Tab(0), Tab(1), new(9, "Chrome", "chrome.exe", "k", false, false)];
        Assert.True(WindowOp.ShouldApply(7, 1, listed, true));
        Assert.False(WindowOp.ShouldApply(7, 2, listed, true));
        Assert.False(WindowOp.ShouldApply(9, 0, listed, true)); // it has no tabs
        Assert.True(WindowOp.ShouldApply(7, null, listed, true)); // the window, as a workflow snaps it
        Assert.False(WindowOp.ShouldApply(7, 1, listed, false));
    }
}
