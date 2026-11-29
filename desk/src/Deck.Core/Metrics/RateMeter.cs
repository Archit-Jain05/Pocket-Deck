namespace Deck.Core;

/// Bytes per second from a growing byte counter.
public sealed class RateMeter
{
    long _total;
    DateTimeOffset? _at;

    /// Null on the first sample, after the counter went backwards (an adapter
    /// reset: measuring starts again from there), or under 100 ms since the
    /// last counted sample (which stays the baseline).
    public double? Add(long total, DateTimeOffset at)
    {
        if (_at is not { } prev || total < _total)
        {
            (_total, _at) = (total, at);
            return null;
        }
        var seconds = (at - prev).TotalSeconds;
        if (seconds < 0.1) return null;
        var rate = (total - _total) / seconds;
        (_total, _at) = (total, at);
        return rate;
    }
}
