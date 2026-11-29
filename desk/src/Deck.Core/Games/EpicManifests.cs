using System.Text.Json;

namespace Deck.Core;

public static class EpicManifests
{
    /// A game's folder from an Epic launcher manifest (.item), or null.
    public static string? InstallLocation(string itemJson)
    {
        try
        {
            using var doc = JsonDocument.Parse(itemJson);
            return doc.RootElement.TryGetProperty("InstallLocation", out var p) && p.ValueKind == JsonValueKind.String ? p.GetString() : null;
        }
        catch (JsonException)
        {
            return null;
        }
    }
}
