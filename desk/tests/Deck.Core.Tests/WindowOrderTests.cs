namespace Deck.Core.Tests;

public class WindowOrderTests
{
    static WinItem W(long hwnd, bool active = false, bool minimised = false, string? title = null) =>
        new(hwnd, title ?? $"w{hwnd}", "x.exe", "k", active, minimised);

    static long[] Order(IReadOnlyList<WinItem> list) => [.. list.Select(w => w.Hwnd)];

    [Fact] public void The_first_list_keeps_the_laptops_order() =>
        Assert.Equal([3, 1, 2], Order(WindowOrder.Keep([], [W(3), W(1), W(2)])));

    [Fact] public void Bringing_a_window_to_the_front_does_not_move_its_tile() {
        IReadOnlyList<WinItem> shown = [W(1, active: true), W(2), W(3)];
        var next = WindowOrder.Keep(shown, [W(3, active: true), W(1), W(2)]); // Windows' Z order after switching to 3
        Assert.Equal([1, 2, 3], Order(next));
        Assert.True(next[2].Active); // the tile shows the new state
        Assert.False(next[0].Active);
    }

    [Fact] public void Minimising_does_not_move_a_tile() {
        IReadOnlyList<WinItem> shown = [W(1), W(2), W(3)];
        var next = WindowOrder.Keep(shown, [W(2), W(3), W(1, minimised: true)]);
        Assert.Equal([1, 2, 3], Order(next));
        Assert.True(next[0].Minimised);
    }

    [Fact] public void New_windows_go_at_the_end_and_closed_ones_drop_out() =>
        Assert.Equal([1, 3, 5, 4], Order(WindowOrder.Keep([W(1), W(2), W(3)], [W(5), W(3), W(4), W(1)])));

    [Fact] public void A_changed_title_comes_through() =>
        Assert.Equal("Inbox (3)", WindowOrder.Keep([W(1, title: "Inbox")], [W(1, title: "Inbox (3)")])[0].Title);
}
