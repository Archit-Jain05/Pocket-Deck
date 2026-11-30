using Microsoft.Extensions.Time.Testing;

namespace Deck.Core.Tests;

public class SystemRulesTests
{
    [Fact] public void Cores_are_logical_processors_in_number_order_without_totals() =>
        Assert.Equal(["0,0", "0,2", "0,10", "1,0"], CoreInstances.Order(["0,10", "_total", "1,0", "0,_total", "0,2", "0,0"]));

    [Fact] public void A_charging_battery_counts_down_to_full() {
        var b = BatteryRules.From(plugged: true, rateMw: 20000, remainingMwh: 40000, fullMwh: 50000, percent: null, secondsLeft: null)!;
        Assert.Equal((80.0, true, true, (double?)20.0, (int?)30), (b.Percent, b.Charging, b.Plugged, b.Watts, b.Minutes));
    }

    [Fact] public void A_draining_battery_counts_down_to_empty() {
        var b = BatteryRules.From(plugged: false, rateMw: -25000, remainingMwh: 50000, fullMwh: 50000, percent: null, secondsLeft: 999)!;
        Assert.Equal((false, (double?)-25.0, (int?)120), (b.Charging, b.Watts, b.Minutes));
    }

    [Fact] public void Without_a_rate_windows_own_estimate_is_used() {
        var b = BatteryRules.From(plugged: false, rateMw: null, remainingMwh: null, fullMwh: null, percent: 55, secondsLeft: 5400)!;
        Assert.Equal((55.0, (double?)null, (int?)90), (b.Percent, b.Watts, b.Minutes));
    }

    [Fact] public void A_full_idle_battery_has_no_time() =>
        Assert.Null(BatteryRules.From(plugged: true, rateMw: 0, remainingMwh: 50420, fullMwh: 50420, percent: 100, secondsLeft: null)!.Minutes);

    [Fact] public void No_figures_at_all_is_no_battery() =>
        Assert.Null(BatteryRules.From(plugged: true, rateMw: null, remainingMwh: null, fullMwh: null, percent: null, secondsLeft: null));

    [Fact] public void The_worst_frame_of_the_last_second() {
        var m = new FpsMeter(new FakeTimeProvider());
        Assert.Null(m.WorstMs());
        foreach (var ms in new[] { 7.0, 21.5, 7.0 }) m.Add(ms);
        Assert.Equal(21.5, m.WorstMs());
    }
}

public class GpuPollerTests
{
    readonly FakeTimeProvider _clock = new();
    bool _awake = true;
    double _load;
    int _reads;

    GpuPoller Poller() => new(() => _awake, () => { _reads++; return new GpuReading(Load: _load); }, _clock);

    GpuReading? Tick(GpuPoller p)
    {
        _clock.Advance(TimeSpan.FromSeconds(1));
        return p.Poll();
    }

    [Fact] public void A_sleeping_gpu_is_never_read() {
        _awake = false;
        var p = Poller();
        var r = Tick(p)!;
        Assert.True(r.Asleep);
        Assert.Null(r.Load);
        Assert.Null(p.LoadNow());
        Assert.Equal(0, _reads);
    }

    [Fact] public void A_busy_gpu_is_read_every_time() {
        _load = 40;
        var p = Poller();
        for (var i = 0; i < 20; i++) Assert.Equal(40, Tick(p)!.Load);
        Assert.Equal(20, _reads);
    }

    [Fact] public void An_idle_gpu_is_left_alone_for_a_while_so_it_can_sleep() {
        var p = Poller();
        for (var i = 0; i < GpuPoller.IdleReads; i++) Tick(p);
        for (var i = 0; i < 20; i++) Assert.Equal(0, Tick(p)!.Load); // the last reading
        Assert.Equal(GpuPoller.IdleReads, _reads);
        for (var i = 0; i < 15; i++) Tick(p);
        Assert.Equal(GpuPoller.IdleReads + 1, _reads); // one look, then rest again
    }

    [Fact] public void Falling_asleep_during_the_rest_shows_at_once() {
        var p = Poller();
        for (var i = 0; i < GpuPoller.IdleReads; i++) Tick(p);
        _awake = false;
        Assert.True(Tick(p)!.Asleep);
    }

    [Fact] public void The_game_check_reads_an_awake_gpu_even_during_a_rest() {
        var p = Poller();
        for (var i = 0; i < GpuPoller.IdleReads; i++) Tick(p);
        _load = 90;
        Assert.Equal(90, p.LoadNow());
        Assert.Equal(90, Tick(p)!.Load); // and busy ends the rest
    }

    [Fact] public void No_gpu_is_null() => Assert.Null(new GpuPoller(() => true, () => null, _clock).Poll());
}
