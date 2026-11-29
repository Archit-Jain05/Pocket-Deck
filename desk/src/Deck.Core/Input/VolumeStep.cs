namespace Deck.Core;

public static class VolumeStep
{
    public const double Step = 0.05;

    /// The level and mute state after a volume command. Levels stay in 0..1.
    public static (double Level, bool Muted) Next(string op, double level, bool muted, double? to) => op switch
    {
        "up" => (Math.Min(1, level + Step), muted),
        "down" => (Math.Max(0, level - Step), muted),
        "mute" => (level, !muted),
        "set" when to is { } v && !double.IsNaN(v) => (Math.Clamp(v, 0, 1), muted),
        "set" => throw new ArgumentException("set needs a level", nameof(to)),
        _ => throw new ArgumentException($"Unknown volume op: {op}", nameof(op)),
    };
}
