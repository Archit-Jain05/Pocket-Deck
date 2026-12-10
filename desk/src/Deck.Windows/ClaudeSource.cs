using System.Globalization;
using System.Text;
using Deck.Core;

namespace Deck.Windows;

/// Claude Code on this laptop: its saved sessions, and opening one.
static class ClaudeSource
{
    const int Tail = 256 * 1024; // Claude Code keeps writing the title near the end
    const int HeadLines = 2000;  // a carried-on session starts with much besides its folder

    static string Home => Environment.GetFolderPath(Environment.SpecialFolder.UserProfile);

    /// The sessions under ~/.claude/projects, most recently used first. Only
    /// each one's working folder and title are taken from it.
    public static IReadOnlyList<ClaudeSession> Sessions()
    {
        var root = Path.Combine(Home, ".claude", "projects");
        if (!Directory.Exists(root)) return [];
        var temp = Path.GetTempPath();
        var found = new List<(ClaudeSession Session, string? ContinuedIn, IReadOnlyList<string> DerivedFrom)>();
        var files = new DirectoryInfo(root).EnumerateDirectories()
            .SelectMany(d => d.EnumerateFiles("*.jsonl"))
            .OrderByDescending(f => f.LastWriteTimeUtc);
        foreach (var file in files)
        {
            var id = Path.GetFileNameWithoutExtension(file.Name);
            if (!Guid.TryParseExact(id, "D", out _)) continue;
            try
            {
                if (ClaudeSessions.FolderFor(Head(file.FullName).Take(HeadLines), file.Directory!.Name) is not { } cwd
                    || cwd.StartsWith(temp, StringComparison.OrdinalIgnoreCase) || !Directory.Exists(cwd))
                    continue;
                var end = End(file.FullName);
                var head = Head(file.FullName).Take(HeadLines).ToList();
                var name = ClaudeSessions.NameFrom(end)
                    ?? "Untitled · " + file.LastWriteTime.ToString("d MMM, HH:mm", CultureInfo.CurrentCulture);
                found.Add((new ClaudeSession(id, name, cwd), ClaudeSessions.ContinuedIn(end), ClaudeSessions.DerivedFrom(head.Concat(end))));
            }
            catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
            if (found.Count >= ClaudeSessions.Max) break;
        }
        return ClaudeSessions.Current(found);
    }

    // Claude Code may be writing the file right now.
    static FileStream Open(string path) => new(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);

    static IEnumerable<string> Head(string path)
    {
        using var reader = new StreamReader(Open(path));
        while (reader.ReadLine() is { } line) yield return line;
    }

    static string[] End(string path)
    {
        using var file = Open(path);
        file.Seek(Math.Max(0, file.Length - Tail), SeekOrigin.Begin);
        using var reader = new StreamReader(file, Encoding.UTF8);
        return reader.ReadToEnd().Split('\n');
    }

    /// %AppData%\PocketDeck\claude.log: one line per opening, kept small.
    static void Log(string line)
    {
        try
        {
            var path = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "PocketDeck", "claude.log");
            if (File.Exists(path) && new FileInfo(path).Length > 64 * 1024) File.Delete(path);
            File.AppendAllText(path, $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} {line}{Environment.NewLine}");
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }

    /// Sends a session's file (and its folder of side files) to the Recycle Bin, so a delete can be undone
    /// from the laptop. Only a session id (a GUID) is accepted, never a path. Null on success, else what's wrong.
    public static string? Delete(string id)
    {
        if (!Guid.TryParseExact(id, "D", out _)) return "That isn't a session.";
        var root = Path.Combine(Home, ".claude", "projects");
        try
        {
            var file = Directory.Exists(root)
                ? new DirectoryInfo(root).EnumerateDirectories().Select(d => Path.Combine(d.FullName, id + ".jsonl")).FirstOrDefault(File.Exists)
                : null;
            if (file is null) return "That conversation is already gone.";
            Log($"delete {id}");
            Microsoft.VisualBasic.FileIO.FileSystem.DeleteFile(file, Microsoft.VisualBasic.FileIO.UIOption.OnlyErrorDialogs, Microsoft.VisualBasic.FileIO.RecycleOption.SendToRecycleBin);
            var side = Path.Combine(Path.GetDirectoryName(file)!, id);
            if (Directory.Exists(side))
                Microsoft.VisualBasic.FileIO.FileSystem.DeleteDirectory(side, Microsoft.VisualBasic.FileIO.UIOption.OnlyErrorDialogs, Microsoft.VisualBasic.FileIO.RecycleOption.SendToRecycleBin);
            return null;
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException or OperationCanceledException)
        {
            Log($"delete failed: {e.GetType().Name} {e.Message}");
            return "The laptop couldn't delete that conversation.";
        }
    }

    /// Opens a Windows Terminal in [folder] running Claude Code, as the user
    /// (never elevated). Null on success, else what's wrong.
    public static string? Start(string folder, string? resume, string? claude, string? shell)
    {
        var terminal = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), @"Microsoft\WindowsApps\wt.exe");
        Log($"open {(resume is null ? "new session" : "resume " + resume)} in {folder}");
        if (claude is null) return "Claude Code isn't installed on the laptop.";
        if (!File.Exists(terminal)) return "Windows Terminal isn't installed on the laptop.";
        if (shell is null) return "PowerShell 7 isn't installed on the laptop.";
        if (!Directory.Exists(folder)) return "That folder isn't there any more.";
        try
        {
            Launcher.Run(terminal, ClaudeSessions.TerminalArgs(folder, shell, claude, resume));
            return null;
        }
        catch (Exception e)
        {
            Log($"failed: {e.GetType().Name} {e.Message}");
            return "The laptop couldn't open a terminal.";
        }
    }
}
