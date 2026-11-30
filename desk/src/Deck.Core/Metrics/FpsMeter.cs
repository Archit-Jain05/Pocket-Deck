namespace Deck.Core;

/// Frames per second from frame times. Counts the newest frames that add up
/// to one second of frame time, so PresentMon flushing frames in bursts
/// doesn't skew it. Null once no frame has arrived for 2 s.
public sealed class FpsMeter(TimeProvider clock)
{
    readonly Lock _gate = new();
    readonly Queue<double> _frames = new();
    double _sum;
    DateTimeOffset _last = DateTimeOffset.MinValue;

    public void Add(double frameMs)
    {
        lock (_gate)
        {
            _frames.Enqueue(frameMs);
            _sum += frameMs;
            while (_frames.Count > 1 && _sum - _frames.Peek() >= 1000) _sum -= _frames.Dequeue();
            _last = clock.GetUtcNow();
        }
    }

    public double? Fps()
    {
        lock (_gate)
        {
            if (_frames.Count == 0 || clock.GetUtcNow() - _last > TimeSpan.FromSeconds(2)) return null;
            return _frames.Count / (_sum / 1000);
        }
    }

    /// The slowest frame of that second in ms, null whenever FPS is.
    public double? WorstMs()
    {
        lock (_gate) return Fps() is null ? null : _frames.Max();
    }
}
