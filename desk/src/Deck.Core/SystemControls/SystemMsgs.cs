namespace Deck.Core;

// Phone → laptop
public sealed record SystemSub(bool On) : Msg;
public sealed record SystemCmd(string Op, int Value) : Msg;          // see SystemScreen.Allowed

// Laptop → phone. Null: the laptop can't offer that control.
public sealed record SystemState(bool? Wifi, string? Network, bool? Bluetooth, int? Brightness, bool? MicMuted, int? PowerMode, bool? BatterySaver) : Msg;
