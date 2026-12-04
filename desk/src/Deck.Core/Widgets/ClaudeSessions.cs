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

    /// The folder to reopen a session from: the one it is kept under (its
    /// project folder is that path with other characters turned to '-'), since
    /// `claude --resume` only looks there. Else the first folder it records.
    public static string? FolderFor(IEnumerable<string> lines, string project)
    {
        string? first = null;
        foreach (var line in lines)
        {
            if (!line.Contains("\"cwd\"") || CwdFrom([line]) is not { } cwd) continue;
            if (string.Equals(string.Concat(cwd.Select(c => char.IsAsciiLetterOrDigit(c) ? c : '-')), project, StringComparison.OrdinalIgnoreCase)) return cwd;
            first ??= cwd;
        }
        return first;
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

    /// Where Claude Code carried this chat on to (it then starts a new session
    /// file and marks the old one). Null if it didn't, or if the chat has been
    /// picked up here again since.
    public static string? ContinuedIn(IEnumerable<string> lines)
    {
        string? into = null;
        foreach (var line in lines)
        {
            var marker = line.Contains("\"continued-in\"");
            if (!marker && (into is null || !(line.Contains("\"user\"") || line.Contains("\"assistant\"")))) continue;
            if (Parse(line) is not { } o) continue;
            switch (Text(o, "type"))
            {
                case "continued-in": into = Text(o, "continuedInSessionId"); break;
                case "user" or "assistant": into = null; break;
            }
        }
        return into;
    }

    /// The chats this one was started from (/clear, resume or fork), as it records them.
    public static IReadOnlyList<string> DerivedFrom(IEnumerable<string> lines)
    {
        var from = new List<string>();
        foreach (var line in lines)
        {
            if (!line.Contains("\"derived-from\"") || Parse(line) is not { } o || Text(o, "type") != "derived-from") continue;
            if (!o.TryGetProperty("sessions", out var list) || list.ValueKind != JsonValueKind.Array) continue;
            foreach (var item in list.EnumerateArray())
                if (item.ValueKind == JsonValueKind.Object && Text(item, "id") is { } id) from.Add(id);
        }
        return from;
    }

    /// Leaves out the chats whose continuation is on the list, and those a listed
    /// chat of the same name and folder was started from (the same chat, carried on).
    public static IReadOnlyList<ClaudeSession> Current(IReadOnlyList<(ClaudeSession Session, string? ContinuedIn, IReadOnlyList<string> DerivedFrom)> all)
    {
        var listed = all.Select(c => c.Session.Id).ToHashSet();
        bool Same(ClaudeSession a, ClaudeSession b) => a.Name == b.Name && string.Equals(a.Folder, b.Folder, StringComparison.OrdinalIgnoreCase);
        return [.. all
            .Where(c => c.ContinuedIn is null || !listed.Contains(c.ContinuedIn))
            .Where(c => !all.Any(d => d.Session.Id != c.Session.Id && d.DerivedFrom.Contains(c.Session.Id) && Same(c.Session, d.Session)))
            .Select(c => c.Session)];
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

    /// Windows Terminal arguments: open [folder] with Claude Code running in
    /// PowerShell ([shell]), reopening the session [resume] if given. The shell
    /// stays open when Claude exits.
    public static string TerminalArgs(string folder, string shell, string claude, string? resume)
    {
        if (resume is not null && !Guid.TryParseExact(resume, "D", out _)) throw new ArgumentException("Not a session id.", nameof(resume));
        // Encoded, so nothing in a path is read as more command, by wt or PowerShell.
        var command = $"& '{claude.Replace("'", "''")}'" + (resume is null ? "" : $" --resume {resume}");
        var encoded = Convert.ToBase64String(System.Text.Encoding.Unicode.GetBytes(command));
        // wt splits commands at ';' unless escaped; a trailing '\' would swallow the closing quote.
        var dir = folder.EndsWith('\\') ? folder + "." : folder;
        return $"-d \"{dir.Replace(";", "\\;")}\" \"{shell.Replace(";", "\\;")}\" -NoLogo -NoExit -EncodedCommand {encoded}";
    }
}
