using System.Text.Json;

namespace Deck.Core;

/// A Claude Code chat that can be reopened. Folder stays on the laptop.
public sealed record ClaudeSession(string Id, string Name, string Folder);

/// Reading Claude Code's session files (JSON lines), and opening one.
public static class ClaudeSessions
{
    public const int Max = 200; // keeps the message small; far more than anyone scrolls
    const int NameLength = 80;

    /// The working folder recorded in a session file.
    public static string? CwdFrom(IEnumerable<string> lines)
    {
        foreach (var line in lines)
            if (Parse(line) is { } o && Text(o, "cwd") is { } cwd) return cwd;
        return null;
    }

    /// The session's name as the lines last gave it: yours (/rename), else
    /// Claude's title, else the agent's. Null if it has none yet.
    public static string? NameFrom(IEnumerable<string> lines)
    {
        string? custom = null, ai = null, agent = null;
        foreach (var line in lines)
        {
            // Chat lines can be megabytes: only look inside the ones that may name it.
            if (!line.Contains("-title\"") && !line.Contains("\"agent-name\"")) continue;
            if (Parse(line) is not { } o) continue;
            switch (Text(o, "type"))
            {
                case "custom-title": custom = Tidy(Text(o, "customTitle")) ?? custom; break;
                case "ai-title": ai = Tidy(Text(o, "aiTitle")) ?? ai; break;
                case "agent-name": agent = Tidy(Text(o, "agentName")) ?? agent; break;
            }
        }
        return custom ?? ai ?? agent;
    }

    static JsonElement? Parse(string line)
    {
        try
        {
            using var doc = JsonDocument.Parse(line);
            return doc.RootElement.ValueKind == JsonValueKind.Object ? doc.RootElement.Clone() : null;
        }
        catch (JsonException) { return null; } // a half-written or cut-off line
    }

    static string? Text(JsonElement o, string name) =>
        o.TryGetProperty(name, out var v) && v.ValueKind == JsonValueKind.String ? v.GetString() : null;

    static string? Tidy(string? name)
    {
        var line = string.Join(' ', (name ?? "").Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries));
        return line.Length == 0 ? null : line.Length > NameLength ? line[..NameLength] : line;
    }

    /// Windows Terminal arguments: open [folder] and run Claude Code in it,
    /// reopening the session [resume] if given.
    public static string TerminalArgs(string folder, string claude, string? resume)
    {
        if (resume is not null && !Guid.TryParseExact(resume, "D", out _)) throw new ArgumentException("Not a session id.", nameof(resume));
        // wt splits commands at ';' unless escaped; a trailing '\' would swallow the closing quote.
        var dir = folder.EndsWith('\\') ? folder + "." : folder;
        return $"-d \"{dir.Replace(";", "\\;")}\" \"{claude.Replace(";", "\\;")}\"" + (resume is null ? "" : $" --resume {resume}");
    }
}
