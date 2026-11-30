namespace Deck.Core.Tests;

public class SnapLayoutTests
{
    static readonly Box Work = new(0, 0, 1920, 1040); // a 1080p screen above a 40 px taskbar

    [Theory]
    [InlineData("left", 0, 0, 960, 1040)]
    [InlineData("right", 960, 0, 960, 1040)]
    [InlineData("top", 0, 0, 1920, 520)]
    [InlineData("bottom", 0, 520, 1920, 520)]
    [InlineData("top-left", 0, 0, 960, 520)]
    [InlineData("top-right", 960, 0, 960, 520)]
    [InlineData("bottom-left", 0, 520, 960, 520)]
    [InlineData("bottom-right", 960, 520, 960, 520)]
    [InlineData("left-third", 0, 0, 640, 1040)]
    [InlineData("center-third", 640, 0, 640, 1040)]
    [InlineData("right-third", 1280, 0, 640, 1040)]
    [InlineData("left-two-thirds", 0, 0, 1280, 1040)]
    [InlineData("right-two-thirds", 640, 0, 1280, 1040)]
    [InlineData("centre", 320, 173, 1280, 693)]
    public void Each_layout_on_a_1080p_screen(string layout, int x, int y, int w, int h) =>
        Assert.Equal(new Box(x, y, w, h), SnapLayout.Rect(layout, Work));

    [Fact] public void Halves_and_thirds_fill_an_odd_size_exactly() {
        var odd = new Box(0, 0, 1367, 767);
        Assert.Equal(1367, SnapLayout.Rect("left", odd).W + SnapLayout.Rect("right", odd).W);
        var (a, b, c) = (SnapLayout.Rect("left-third", odd), SnapLayout.Rect("center-third", odd), SnapLayout.Rect("right-third", odd));
        Assert.Equal(a.X + a.W, b.X);
        Assert.Equal(b.X + b.W, c.X);
        Assert.Equal(1367, c.X + c.W);
        Assert.Equal(767, SnapLayout.Rect("top", odd).H + SnapLayout.Rect("bottom", odd).H);
    }

    [Fact] public void A_second_screen_is_offset() =>
        Assert.Equal(new Box(1920, 0, 1280, 1400), SnapLayout.Rect("left", new Box(1920, 0, 2560, 1400)));

    [Fact] public void Unknown_layouts_are_refused() {
        Assert.Throws<ArgumentException>(() => SnapLayout.Rect("left-quarter", Work));
        Assert.Throws<ArgumentException>(() => SnapLayout.Rect("maximise", Work)); // not a rectangle: Windows maximises
        Assert.False(SnapLayout.IsSnap("toggle"));
        Assert.True(SnapLayout.IsSnap("right-third"));
        Assert.True(SnapLayout.IsSnap("maximise"));
    }

    [Fact] public void Invisible_borders_are_added_back_so_the_visible_window_lands_on_the_target() {
        // Windows 11: the window rect is 7 px bigger than what you see on the left, right and bottom.
        var window = new Box(100, 100, 814, 607);
        var visible = new Box(107, 100, 800, 600);
        Assert.Equal(new Box(-7, 0, 974, 1047), SnapLayout.Adjust(new Box(0, 0, 960, 1040), window, visible));
    }

    [Fact] public void Snap_layouts_are_window_ops() {
        Assert.Equal("left", WindowOp.Decide("left", false, false));
        Assert.Equal("maximise", WindowOp.Decide("maximise", true, true));
    }
}
