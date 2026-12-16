namespace Deck.Core.Tests;

public class SecureKeysTests
{
    [Fact]
    public void A_press_survives_the_trip()
    {
        ushort[] keys = [0x11, 0x12, 0x2E];
        Assert.Equal(keys, SecureKeys.Read(new MemoryStream(SecureKeys.Encode(keys))));
    }

    [Theory]
    [InlineData(new byte[] { })]
    [InlineData(new byte[] { 0 })]
    [InlineData(new byte[] { 9, 1, 2, 3, 4, 5, 6, 7, 8, 9 })] // too many
    [InlineData(new byte[] { 2, 0x41 })] // cut short
    [InlineData(new byte[] { 1, 255 })]
    public void Anything_else_is_dropped(byte[] sent) => Assert.Null(SecureKeys.Read(new MemoryStream(sent)));

    [Fact]
    public void Nothing_unreasonable_is_sent()
    {
        Assert.Empty(SecureKeys.Encode([]));
        Assert.Empty(SecureKeys.Encode([300]));
    }
}
