namespace Deck.Core.Tests;

public class KeyboardKeysTests
{
    [Theory]
    [InlineData("minus", 0xBD)]
    [InlineData("num7", 0x67)]
    [InlineData("win", 0x5B)]
    [InlineData("capslock", 0x14)]
    public void The_phone_keyboards_keys_parse(string combo, int vk) => Assert.Equal([(ushort)vk], KeyCombo.Parse(combo));

    [Fact] public void A_shifted_punctuation_key_parses() => Assert.Equal([(ushort)0x10, (ushort)0xBF], KeyCombo.Parse("shift+slash"));
}
