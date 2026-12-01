using System.Globalization;
using System.Text.Json;

namespace Deck.Core;

/// `cswap list --json`, cut down to what the desktop widget shows. Emails are
/// reduced to their local part and nothing else about the account is kept.
public static class AiLimitsParser
{
    const int Rows = 4; // as many as the widget has

    public static AiLimits Parse(string? json)
    {
        if (!string.IsNullOrWhiteSpace(json))
        {
            try
            {
                using var doc = JsonDocument.Parse(json);
                if (Get(doc.RootElement, "accounts") is { ValueKind: JsonValueKind.Array } accounts)
                    return new AiLimits(true, [.. accounts.EnumerateArray()
                        .Where(a => a.ValueKind == JsonValueKind.Object).Take(Rows).Select(Account)]);
            }
            catch (JsonException) { } // an error message instead of JSON
        }
        return new AiLimits(false, []);
    }

    static AiAccount Account(JsonElement a)
    {
        var email = Get(a, "email") is { ValueKind: JsonValueKind.String } e ? e.GetString()! : "";
        var name = email.Split('@')[0];
        var usage = Get(a, "usageStatus") is { ValueKind: JsonValueKind.String } s && s.GetString() == "ok" ? Get(a, "usage") : null;
        return new AiAccount(name.Length == 0 ? "account" : name, Get(a, "active")?.ValueKind == JsonValueKind.True,
            Window(usage, "fiveHour"), Window(usage, "sevenDay"),
            Get(a, "number") is { ValueKind: JsonValueKind.Number } n && n.TryGetInt32(out var number) ? number : 0);
    }

    static AiWindow? Window(JsonElement? usage, string name)
    {
        if (usage is not { } u || Get(u, name) is not { } w || Get(w, "pct") is not { ValueKind: JsonValueKind.Number } pct) return null;
        long? resets = Get(w, "resetsAt") is { ValueKind: JsonValueKind.String } r
            && DateTimeOffset.TryParse(r.GetString(), CultureInfo.InvariantCulture, DateTimeStyles.AssumeUniversal, out var at)
                ? at.ToUnixTimeSeconds() : null;
        return new AiWindow(pct.GetDouble(), resets);
    }

    static JsonElement? Get(JsonElement e, string name) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var v) ? v : null;
}
