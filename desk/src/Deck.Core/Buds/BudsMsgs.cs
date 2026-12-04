namespace Deck.Core;

// Phone → laptop
public sealed record BudsSub(bool On) : Msg;
public sealed record BudsCmd(string Op, int Value) : Msg; // see BudsScreen.Allowed

/// Laptop → phone: the Galaxy Buds that are connected to the laptop. Null
/// numbers: not reported (a bud out of range, a case that isn't saying).
/// Equaliser: the preset (0 normal, 1 bass boost, 2 soft, 3 dynamic, 4 clear, 5 treble boost).
/// Places: "ear", "out", "case". Busy: another program (Samsung's own) has the buds' link, so nothing can be read or changed.
public sealed record BudsState(string? Name, bool Connected, int? Left, int? Right, int? Case, string? LeftPlace, string? RightPlace, bool Busy = false, int? Equaliser = null) : Msg;
