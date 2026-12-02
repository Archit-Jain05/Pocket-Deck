namespace Deck.Core.Tests;

public class TaskbarFilterTests
{
    [Theory]
    [InlineData(true,  false, false, false, false, "Chrome", true)]   // ordinary window
    [InlineData(false, false, false, false, false, "Hidden", false)]  // not visible
    [InlineData(true,  true,  false, false, false, "Store",  false)]  // cloaked (other desktop / suspended app)
    [InlineData(true,  false, true,  false, false, "Tool",   false)]  // tool window
    [InlineData(true,  false, false, false, true,  "Dialog", false)]  // owned, no APPWINDOW
    [InlineData(true,  false, false, true,  true,  "Owned",  true)]   // owned but APPWINDOW
    [InlineData(true,  false, false, false, false, "",       false)]  // no title
    public void Taskbar_rule(bool visible, bool cloaked, bool tool, bool app, bool owner, string title, bool expected) =>
        Assert.Equal(expected, TaskbarFilter.IsTaskbarWindow(new(1, title, visible, cloaked, tool, app, owner)));
}

public class WindowOpTests
{
    [Theory]
    [InlineData("toggle", true,  false, "minimise")]
    [InlineData("toggle", false, false, "front")]
    [InlineData("toggle", false, true,  "front")]
    [InlineData("toggle", true,  true,  "front")]
    [InlineData("minimise", false, false, "minimise")]
    [InlineData("front", true, false, "front")]
    [InlineData("close", true, false, "close")]
    [InlineData("close", false, true, "close")]
    public void Toggle_rule(string op, bool fg, bool min, string expected) => Assert.Equal(expected, WindowOp.Decide(op, fg, min));

    [Fact] public void Unknown_op_is_refused() =>
        Assert.Throws<ArgumentException>(() => WindowOp.Decide("kill", false, false));

    static readonly WinItem Seven = new(7, "Chrome", "chrome.exe", "k", false, false);

    [Fact] public void WindowCommands_ignores_a_handle_that_is_not_in_the_last_list() {
        Assert.False(WindowOp.ShouldApply(42, null, [Seven], isWindow: true));
        Assert.False(WindowOp.ShouldApply(7, null, [Seven], isWindow: false));
        Assert.True(WindowOp.ShouldApply(7, null, [Seven], isWindow: true));
    }
}
