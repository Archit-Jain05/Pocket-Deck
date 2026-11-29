namespace Deck.Core.Tests;

public class KeyComboTests
{
    [Fact] public void Ctrl_shift_m() => Assert.Equal(new ushort[] { 0x11, 0x10, 0x4D }, KeyCombo.Parse("Ctrl+Shift+M"));
    [Fact] public void Win_d() => Assert.Equal(new ushort[] { 0x5B, 0x44 }, KeyCombo.Parse("win+d"));
    [Fact] public void F13() => Assert.Equal(new ushort[] { 0x7C }, KeyCombo.Parse("f13"));
    [Fact] public void Alt_f4_and_named_keys() {
        Assert.Equal(new ushort[] { 0x12, 0x73 }, KeyCombo.Parse("alt+f4"));
        Assert.Equal(new ushort[] { 0x11, 0x12, 0x2E }, KeyCombo.Parse("ctrl+alt+delete"));
        Assert.Equal(new ushort[] { 0x5B, 0x10, 0x53 }, KeyCombo.Parse("win+shift+s"));
        Assert.Equal(new ushort[] { 0x2C }, KeyCombo.Parse("printscreen"));
        Assert.Equal(new ushort[] { 0x11, 0x30 }, KeyCombo.Parse("ctrl+0"));
        Assert.Equal(new ushort[] { 0x22 }, KeyCombo.Parse("pgdn"));
    }

    [Theory]
    [InlineData("")] [InlineData("ctrl")] [InlineData("ctrl+")] [InlineData("ctrl+a+b")] [InlineData("cmd /c del")] [InlineData("f25")]
    [InlineData("f0")] [InlineData("a+ctrl")] [InlineData("ctrl+ctrl+a")] [InlineData("ctrl++a")] [InlineData("é")]
    public void Rejects(string bad) => Assert.Throws<FormatException>(() => KeyCombo.Parse(bad));

    [Theory]
    [InlineData("playpause", 0xB3)] [InlineData("next", 0xB0)] [InlineData("prev", 0xB1)] [InlineData("stop", 0xB2)]
    public void Media_keys(string op, ushort vk) => Assert.Equal(vk, KeyCombo.MediaKey(op));

    [Fact] public void Unknown_media_op_is_refused() => Assert.Throws<ArgumentException>(() => KeyCombo.MediaKey("eject"));
}

public class VolumeStepTests
{
    [Fact] public void Up_and_down_step_by_five_percent() {
        Assert.Equal((0.55, false), VolumeStep.Next("up", 0.5, false, null), Tolerance);
        Assert.Equal((0.45, false), VolumeStep.Next("down", 0.5, false, null), Tolerance);
    }

    [Fact] public void Clamped_to_zero_and_one() {
        Assert.Equal((1.0, false), VolumeStep.Next("up", 0.98, false, null), Tolerance);
        Assert.Equal((0.0, false), VolumeStep.Next("down", 0.02, false, null), Tolerance);
        Assert.Equal((1.0, false), VolumeStep.Next("set", 0.5, false, 7), Tolerance);
        Assert.Equal((0.0, false), VolumeStep.Next("set", 0.5, false, -1), Tolerance);
    }

    [Fact] public void Set_takes_the_level() => Assert.Equal((0.3, false), VolumeStep.Next("set", 0.9, false, 0.3), Tolerance);

    [Fact] public void Mute_toggles_and_keeps_the_level() {
        Assert.Equal((0.4, true), VolumeStep.Next("mute", 0.4, false, null), Tolerance);
        Assert.Equal((0.4, false), VolumeStep.Next("mute", 0.4, true, null), Tolerance);
    }

    [Fact] public void Set_without_a_level_is_refused() => Assert.Throws<ArgumentException>(() => VolumeStep.Next("set", 0.5, false, null));
    [Fact] public void Unknown_op_is_refused() => Assert.Throws<ArgumentException>(() => VolumeStep.Next("max", 0.5, false, null));
    [Fact] public void Not_a_number_is_refused() => Assert.Throws<ArgumentException>(() => VolumeStep.Next("set", 0.5, false, double.NaN));

    static readonly IEqualityComparer<(double, bool)> Tolerance =
        EqualityComparer<(double, bool)>.Create((a, b) => Math.Abs(a.Item1 - b.Item1) < 1e-9 && a.Item2 == b.Item2);
}
