using System.Text.Json;

namespace Deck.Core;

/// A folder Claude Code can be started in. Path stays on the laptop.
public sealed record ClaudeDir(string Id, string Name, string Path);

public static class ClaudeProjects
{
    public const int Max = 10; // one page of tiles

    /// The folders pinned in Desk's settings, then recently used ones.
    public static IReadOnlyList<ClaudeDir> Build(IEnumerable<string> pinned, IEnumerable<string> recent)
    {
        var paths = pinned.Concat(recent)
            .Where(p => !string.IsNullOrWhiteSpace(p))
            .Select(Trim)
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .Take(Max).ToList();
        var shared = paths.Select(Leaf).GroupBy(n => n, StringComparer.OrdinalIgnoreCase)
            .Where(g => g.Count() > 1).Select(g => g.Key).ToHashSet(StringComparer.OrdinalIgnoreCase);
        return [.. paths.Select(p =>
        {
            var name = Leaf(p);
            if (shared.Contains(name) && Path.GetDirectoryName(p) is { } parent) name = $@"{Leaf(parent)}\{name}";
            return new ClaudeDir(AppCatalog.Hash("claude:" + p), name, p);
        })];
    }

    static string Trim(string p) => p.Length > 3 ? p.TrimEnd('\\', '/') : p; // "D:\" keeps its slash

    static string Leaf(string p) => Path.GetFileName(p) is { Length: > 0 } name ? name : p;

    /// The working folder recorded in a Claude Code session file (JSON lines).
    public static string? CwdFrom(IEnumerable<string> lines)
    {
        foreach (var line in lines)
        {
            try
            {
                using var doc = JsonDocument.Parse(line);
                if (doc.RootElement.ValueKind == JsonValueKind.Object && doc.RootElement.TryGetProperty("cwd", out var cwd)
                    && cwd.ValueKind == JsonValueKind.String)
                    return cwd.GetString();
            }
            catch (JsonException) { } // a half-written line
        }
        return null;
    }

    /// Windows Terminal arguments: open [folder] and run Claude Code in it.
    public static string TerminalArgs(string folder, string claude, bool resume)
    {
        // wt splits commands at ';' unless escaped; a trailing '\' would swallow the closing quote.
        var dir = folder.EndsWith('\\') ? folder + "." : folder;
        return $"-d \"{dir.Replace(";", "\\;")}\" \"{claude.Replace(";", "\\;")}\"" + (resume ? " --continue" : "");
    }
}
