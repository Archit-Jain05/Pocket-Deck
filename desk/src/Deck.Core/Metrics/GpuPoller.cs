namespace Deck.Core;

/// Load in %, temperature in °C, clocks in MHz, memory in bytes, power in W.
/// Asleep: powered down, so nothing was asked of it.
public sealed record GpuReading(
    bool Asleep = false, double? Load = null, double? Temp = null, double? Clock = null, double? MemClock = null,
    long? MemUsed = null, long? MemTotal = null, double? Power = null, double? PowerLimit = null);

/// Reads a laptop's graphics card without keeping it up: a sleeping one is
/// never asked ([awake] must not wake it), and one that stays idle is left
/// alone for [Rest] between looks, so it gets the chance to fall asleep.
/// [read] returns null when there's no GPU to read.
public sealed class GpuPoller(Func<bool> awake, Func<GpuReading?> read, TimeProvider clock)
{
    public const int IdleReads = 5;
    public static readonly TimeSpan Rest = TimeSpan.FromSeconds(30);
    static readonly GpuReading Sleeping = new(Asleep: true);

    GpuReading? _last;
    DateTimeOffset _restUntil = DateTimeOffset.MinValue;
    int _idle;

    /// For the stats: during a rest, the reading from before it.
    // ponytail: an idle GPU that can't sleep (it drives a screen) updates only every 30 s.
    public GpuReading? Poll()
    {
        if (!awake()) return _last = Sleeping;
        if (_last is { Asleep: false } && clock.GetUtcNow() < _restUntil) return _last;
        return Read();
    }

    /// For the game check, which can't wait out a rest: the load now, null if asleep.
    public double? LoadNow() => awake() ? Read()?.Load : null;

    GpuReading? Read()
    {
        _last = read();
        if (_last?.Load is 0)
        {
            if (++_idle >= IdleReads) (_idle, _restUntil) = (IdleReads - 1, clock.GetUtcNow() + Rest);
        }
        else (_idle, _restUntil) = (0, DateTimeOffset.MinValue);
        return _last;
    }
}
