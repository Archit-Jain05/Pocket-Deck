namespace Deck.Core;

// Phone → laptop
public sealed record BudsSub(bool On) : Msg;

/// Laptop → phone: the Galaxy Buds that are connected to the laptop. Null
/// numbers: not reported (a bud out of range, a case that isn't saying).
/// Places: "ear", "out", "case".
public sealed record BudsState(string? Name, bool Connected, int? Left, int? Right, int? Case, string? LeftPlace, string? RightPlace) : Msg;
