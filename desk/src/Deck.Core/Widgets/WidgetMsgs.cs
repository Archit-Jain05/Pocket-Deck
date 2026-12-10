namespace Deck.Core;

// The desktop widget pages: AI usage limits, device batteries and To Do.

/// A widget command from the phone.
public abstract record WidgetMsg : Msg;

/// Widget is ai, batteries, todo, claude or github. On while the phone is showing that page.
public sealed record WidgetSub(string Widget, bool On) : WidgetMsg;

/// Tick a listed task off (Done) or reopen a completed one.
public sealed record TodoTick(string Id, bool Done) : WidgetMsg;

/// Open Claude Code on the laptop: Resume reopens the listed session, otherwise
/// a new one starts in its folder.
public sealed record ClaudeStart(string Id, bool Resume = false) : WidgetMsg;

/// Delete a listed session: its conversation goes to the laptop's Recycle Bin.
public sealed record ClaudeDelete(string Id) : WidgetMsg;

/// Make a listed cswap account (by its number) the active one.
public sealed record ClaudeSwitch(int Number) : WidgetMsg;

// Laptop → phone

public sealed record ClaudeState(IReadOnlyList<ClaudeEntry> Sessions) : Msg;
public sealed record ClaudeEntry(string Id, string Name);

public sealed record AiLimits(bool Available, IReadOnlyList<AiAccount> Accounts) : Msg;
public sealed record AiAccount(string Name, bool Active, AiWindow? FiveHour, AiWindow? Week, int Number = 0); // Number: cswap's
public sealed record AiWindow(double Pct, long? ResetsAt);              // ResetsAt: Unix seconds

public sealed record Batteries(bool Pulse, IReadOnlyList<DeviceBattery> Items) : Msg;
public sealed record DeviceBattery(string Name, int? Level, string Kind, bool Charging);

/// The `todo` message.
public sealed record TodoState(bool Pulse, IReadOnlyList<TodoList> Lists, IReadOnlyList<TodoTask> Tasks, int Pending, long? Synced) : Msg;
public sealed record TodoList(string Id, string Name, bool IsDefault);
/// Id is null while the task can't be ticked yet (waiting to be saved). Due is yyyy-MM-dd.
public sealed record TodoTask(string? Id, string List, string Title, string? Due, bool Important, bool Repeating, bool Done);
