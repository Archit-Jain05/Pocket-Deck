using Microsoft.Extensions.Time.Testing;

namespace Deck.Core.Tests;

public class PresentMonTests
{
    static string[] Fixture(string name) => File.ReadAllLines(Path.Combine(AppContext.BaseDirectory, "fixtures", name));

    [Fact] public void Finds_the_frame_column_in_both_versions() {
        Assert.Equal(11, PresentMonCsv.FrameColumn(Fixture("presentmon-v1.csv")[0]));
        Assert.Equal(10, PresentMonCsv.FrameColumn(Fixture("presentmon-v2.csv")[0]));
        Assert.Equal(-1, PresentMonCsv.FrameColumn("Application,ProcessID,Something"));
    }

    [Fact] public void Reads_frame_times_from_the_fixture_rows() {
        foreach (var (file, expected) in new[] { ("presentmon-v1.csv", 16.647), ("presentmon-v2.csv", 6.994) })
        {
            var lines = Fixture(file);
            var column = PresentMonCsv.FrameColumn(lines[0]);
            var frames = lines.Skip(1).Select(l => PresentMonCsv.FrameMs(l, column)).ToList();
            Assert.Equal(10, frames.Count);
            Assert.All(frames, f => Assert.NotNull(f));
            Assert.Equal(expected, frames.Average()!.Value, 2);
        }
    }

    [Theory]
    [InlineData("game.exe,1,,", 2)]
    [InlineData("game.exe,1,NA,", 2)]
    [InlineData("game.exe,1,abc", 2)]
    [InlineData("game.exe,1", 5)]
    [InlineData("game.exe,1,16.6", -1)]
    public void A_blank_text_or_missing_field_is_null(string line, int column) => Assert.Null(PresentMonCsv.FrameMs(line, column));

    [Fact] public void Sixty_frames_of_16_7_ms_in_a_second_is_60_fps() {
        var clock = new FakeTimeProvider();
        var m = new FpsMeter(clock);
        for (var i = 0; i < 60; i++) { m.Add(16.7); clock.Advance(TimeSpan.FromMilliseconds(16.7)); }
        Assert.Equal(60, m.Fps()!.Value, 0.5);
    }

    [Fact] public void A_burst_of_buffered_frames_still_reads_right() {
        var clock = new FakeTimeProvider();
        var m = new FpsMeter(clock);
        for (var i = 0; i < 144; i++) m.Add(6.944); // PresentMon flushed a second of 144 fps at once
        Assert.Equal(144, m.Fps()!.Value, 0.5);
    }

    [Fact] public void No_frames_for_2_s_is_null() {
        var clock = new FakeTimeProvider();
        var m = new FpsMeter(clock);
        Assert.Null(m.Fps());
        m.Add(16.7);
        clock.Advance(TimeSpan.FromSeconds(1.9));
        Assert.NotNull(m.Fps());
        clock.Advance(TimeSpan.FromSeconds(0.2));
        Assert.Null(m.Fps());
    }
}
