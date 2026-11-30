using System.Text.Json;

namespace Deck.Core;

/// A command the user defined in Desk's settings.json. Only the laptop sees
/// Path and Args.
public sealed record DeskCommand(string Name = "", string Path = "", string Args = "");

/// The "Commands" list of settings.json, and the ids phones name them by.
public static class CommandList
{
    sealed record SettingsFile(List<DeskCommand?>? Commands);

    static readonly JsonSerializerOptions Options = new() { PropertyNameCaseInsensitive = true };

    /// The usable commands (a name and a path, one per name). Null if the
    /// file isn't valid.
    public static IReadOnlyList<DeskCommand>? Read(string settingsJson)
    {
        try
        {
            var commands = JsonSerializer.Deserialize<SettingsFile>(settingsJson, Options)?.Commands ?? [];
            return
            [
                .. commands
                    .OfType<DeskCommand>()
                    .Where(c => !string.IsNullOrWhiteSpace(c.Name) && !string.IsNullOrWhiteSpace(c.Path))
                    .Select(c => c with { Args = c.Args ?? "" })
                    .DistinctBy(c => c.Name, StringComparer.OrdinalIgnoreCase),
            ];
        }
        catch (JsonException) { return null; }
    }

    /// From the name, so a command keeps its id when its path changes.
    public static string Id(string name) => AppCatalog.Hash("cmd:" + name);

    public static DeskCommand? Find(IReadOnlyList<DeskCommand> all, string id) => all.FirstOrDefault(c => Id(c.Name) == id);
}
