namespace Deck.Core.Tests;

public class MouseRuleTests
{
    [Theory]
    [InlineData("move")] [InlineData("scroll")] [InlineData("left")] [InlineData("right")] [InlineData("down")] [InlineData("up")] [InlineData("zoom")] [InlineData("switch")] [InlineData("switch_end")] [InlineData("switch_cancel")]
    public void Known_ops_pass(string op) => Assert.NotNull(MouseRule.Check(new MouseCmd(op, 1, 2)));

    [Fact] public void Unknown_ops_are_refused() => Assert.Null(MouseRule.Check(new MouseCmd("teleport")));

    [Fact] public void Distances_are_bounded() {
        var m = MouseRule.Check(new MouseCmd("move", 1_000_000, -1_000_000))!;
        Assert.Equal((2000, -2000), (m.Dx, m.Dy));
    }
}
