using System.Text;

namespace Deck.Core.Tests;

public class MediaTests
{
    [Theory]
    [InlineData("Spotify.exe", "Spotify")]
    [InlineData("SpotifyAB.SpotifyMusic_zpdnekdrzrea0!Spotify", "Spotify")]
    [InlineData("chrome.exe", "Chrome")]
    [InlineData("Chrome", "Chrome")]
    [InlineData("MSEdge", "Edge")]
    [InlineData("308046B0AF4A39CB", "Firefox")]
    [InlineData("vlc.exe", "VLC")]
    [InlineData("Microsoft.ZuneMusic_8wekyb3d8bbwe!Microsoft.ZuneMusic", "ZuneMusic")]
    [InlineData(@"C:\Apps\foobar2000.exe", "Foobar2000")]
    [InlineData("", "")]
    public void Names_the_source_app(string id, string name) => Assert.Equal(name, MediaRules.AppName(id));

    [Theory]
    [InlineData(10, 4, true, 14)]   // moves on while playing
    [InlineData(10, 4, false, 10)]  // stays while paused
    [InlineData(98, 30, true, 100)] // never past the end
    [InlineData(10, -3, true, 10)]  // a clock that went backwards
    public void Position_now(double position, double age, bool playing, double expected) =>
        Assert.Equal(expected, MediaRules.PositionNow(position, TimeSpan.FromSeconds(age), playing, 1, 100));

    [Fact] public void Position_follows_the_playback_rate() =>
        Assert.Equal(18, MediaRules.PositionNow(10, TimeSpan.FromSeconds(4), true, 2, 100));

    [Fact] public void Unknown_length_does_not_cap_the_position() =>
        Assert.Equal(14, MediaRules.PositionNow(10, TimeSpan.FromSeconds(4), true, 1, 0));

    [Theory] [InlineData(-5, 0)] [InlineData(50, 50)] [InlineData(500, 100)]
    public void Seek_stays_inside_the_track(double asked, double expected) => Assert.Equal(expected, MediaRules.ClampSeek(asked, 100));

    [Theory]
    [InlineData(3000, 3000, 384, 384)]
    [InlineData(1280, 720, 384, 216)]
    [InlineData(100, 80, 100, 80)]   // small art is left alone
    [InlineData(10000, 1, 384, 1)]
    public void Art_fits_in_the_box(uint w, uint h, uint toW, uint toH) => Assert.Equal((toW, toH), MediaRules.ArtSize(w, h));

    [Fact] public void Long_text_is_cut_without_splitting_a_character()
    {
        Assert.Equal("short", MediaRules.Trim("short"));
        var cut = MediaRules.Trim(new string('a', MediaRules.MaxText - 1) + "🎵 and more");
        Assert.Equal(new string('a', MediaRules.MaxText - 1), cut);
    }

    [Fact] public void Full_size_art_fits_one_protocol_line()
    {
        // The worst a 384 px PNG can be: 4 bytes a pixel plus a filter byte a row, uncompressed.
        var png = new byte[MediaRules.ArtSide * MediaRules.ArtSide * 4 + MediaRules.ArtSide + 1024];
        new Random(1).NextBytes(png);
        var icon = MediaRules.ArtMessage("art:x", png);
        Assert.NotNull(icon);
        Assert.True(Encoding.UTF8.GetByteCount(Protocol.Serialize(icon)) <= LineFramer.MaxLine);
    }

    [Fact] public void Art_too_big_for_a_line_is_not_sent() => Assert.Null(MediaRules.ArtMessage("art:x", new byte[900_000]));

    [Fact] public void Art_key_depends_only_on_the_picture()
    {
        Assert.Equal(MediaRules.ArtKey([1, 2, 3]), MediaRules.ArtKey([1, 2, 3]));
        Assert.NotEqual(MediaRules.ArtKey([1, 2, 3]), MediaRules.ArtKey([1, 2, 4]));
        Assert.StartsWith("art:", MediaRules.ArtKey([1]));
    }

    [Fact] public async Task Seek_before_pairing_is_ignored()
    {
        var (hub, _, handler, _, a) = Make.Hub();
        await hub.OnLineAsync(a, """{"t":"media_seek","position":3}""");
        Assert.Empty(handler.Commands);
    }
}
