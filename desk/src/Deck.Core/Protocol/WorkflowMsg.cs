using System.Text.Json.Serialization;

namespace Deck.Core;

// Phone → laptop
public sealed record CommandsGet : Msg;
public sealed record Workflow(IReadOnlyList<WorkflowStep> Steps) : Msg;

// Laptop → phone
public sealed record Commands(IReadOnlyList<CommandItem> Items) : Msg;

/// Kind: app | keys | media | command. Value: an app id, a key combo, a media
/// op or a command id. Never a path or a command line. Snap: app steps only.
public sealed record WorkflowStep(string Kind, string Value,
    [property: JsonIgnore(Condition = JsonIgnoreCondition.WhenWritingNull)] string? Snap = null);

/// A command as the phone sees it; its path and arguments stay on the laptop.
public sealed record CommandItem(string Id, string Name);
