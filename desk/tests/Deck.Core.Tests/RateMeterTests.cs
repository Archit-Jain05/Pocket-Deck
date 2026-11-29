namespace Deck.Core.Tests;

public class RateMeterTests
{
    static readonly DateTimeOffset T0 = DateTimeOffset.Parse("2026-11-29T12:00:00Z");

    [Fact] public void First_sample_is_null() => Assert.Null(new RateMeter().Add(1000, T0));

    [Fact] public void One_megabyte_over_one_second_is_one_megabyte_per_second() {
        var m = new RateMeter();
        m.Add(5_000_000, T0);
        Assert.Equal(1_000_000, m.Add(6_000_000, T0.AddSeconds(1)));
    }

    [Fact] public void A_counter_that_goes_backwards_gives_null_then_recovers() {
        var m = new RateMeter();
        m.Add(5_000_000, T0);
        Assert.Null(m.Add(100, T0.AddSeconds(1)));             // adapter reset
        Assert.Equal(400, m.Add(500, T0.AddSeconds(2)));      // measured from the reset
    }

    [Fact] public void Samples_closer_than_100_ms_give_null_and_keep_the_baseline() {
        var m = new RateMeter();
        m.Add(0, T0);
        Assert.Null(m.Add(50, T0.AddMilliseconds(50)));
        Assert.Equal(500, m.Add(500, T0.AddSeconds(1)));      // over the full second
    }
}
