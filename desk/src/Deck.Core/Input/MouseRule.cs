namespace Deck.Core;

/// The only things a phone may do with the mouse, with bounded distances.
public static class MouseRule
{
    public const int Max = 2000;

    /// The command with its distances clamped, or null for an unknown op.
    public static MouseCmd? Check(MouseCmd m) =>
        m.Op is "move" or "scroll" or "zoom" or "left" or "right" or "down" or "up" or "switch" or "switch_end" or "switch_cancel"
            ? m with { Dx = Math.Clamp(m.Dx, -Max, Max), Dy = Math.Clamp(m.Dy, -Max, Max) }
            : null;
}
