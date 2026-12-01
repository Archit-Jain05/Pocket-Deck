using Deck.Core;

namespace Deck.Windows;

/// Claude Code on this laptop: where it was used lately, and opening it.
static class ClaudeSource
{
    static string Home => Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);

    /// Folders of the most recently used sessions under ~/.claude/projects,
    /// newest first. Only each session's working folder is read.
    public static IReadOnlyList<string> Recent()
    {
        var root = Path.Combine(Home, ".claude", "projects");
        if (!Directory.Exists(root)) return [];
        var temp = Path.GetTempPath();
        var found = new List<string>();
        var latest = new DirectoryInfo(root).EnumerateDirectories()
            .Select(d => d.EnumerateFiles("*.jsonl").MaxBy(f => f.LastWriteTimeUtc))
            .OfType<FileInfo>()
            .OrderByDescending(f => f.LastWriteTimeUtc);
        foreach (var file in latest)
        {
            try
            {
                if (ClaudeProjects.CwdFrom(Lines(file.FullName).Take(40)) is { } cwd
                    && !cwd.StartsWith(temp, StringComparison.OrdinalIgnoreCase) && Directory.Exists(cwd))
                    found.Add(cwd);
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            if (found.Count >= ClaudeProjects.Max) break;
        }
        return found;
    }

    static IEnumerable<string> Lines(string path)
    {
        // Claude Code may be writing it right now.
        using var reader = new StreamReader(new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete));
        while (reader.ReadLine() is { } line) yield return line;
    }

    /// Opens a Windows Terminal in [folder] running Claude Code, as the user
    /// (never elevated). Null on success, else what's wrong.
    public static string? Start(string folder, bool resume, string? claude)
    {
        var terminal = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Microsoft\WindowsApps\wt.exe");
        if (claude is null) return "Claude Code isn't installed on the laptop.";
        if (!File.Exists(terminal)) return "Windows Terminal isn't installed on the laptop.";
        if (!Directory.Exists(folder)) return "That folder isn't there any more.";
        try
        {
            Launcher.Run(terminal, ClaudeProjects.TerminalArgs(folder, claude, resume));
            return null;
        }
        catch (Exception) { return "The laptop couldn't open a terminal."; }
    }
}
