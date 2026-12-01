using System.Text.Json;
using Deck.Core;

namespace Desk;

/// %AppData%\PocketDeck\settings.json. Created with defaults on first run.
public sealed class Settings
{
    public string AdbPath { get; set; } = "";
    public List<string> AlwaysGames { get; set; } = [];
    public List<string> NeverGames { get; set; } = [];
    public string PresentMonPath { get; set; } = "";
    /// What workflows may run: {"Name", "Path", "Args"}. Edited by hand; read afresh when a phone asks.
    public List<DeskCommand> Commands { get; set; } = [];

    /// Folders always offered on the phone's Claude Code page, before recently used ones. Edited by hand.
    public List<string> ClaudeProjects { get; set; } = [];

    public static string Folder { get; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "PocketDeck");

    static string FilePath => Path.Combine(Folder, "settings.json");
    static readonly JsonSerializerOptions Json = new() { WriteIndented = true, PropertyNameCaseInsensitive = true };

    /// The commands as the file has them now. Null if it isn't valid.
    public static IReadOnlyList<DeskCommand>? ReadCommands()
    {
        try { return File.Exists(FilePath) ? CommandList.Read(File.ReadAllText(FilePath)) : []; }
        catch (IOException) { return null; }
    }

    /// The pinned Claude Code folders as the file has them now.
    public static IReadOnlyList<string> ReadClaudeProjects()
    {
        try { return File.Exists(FilePath) ? (JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath), Json)?.ClaudeProjects ?? []) : []; }
        catch (Exception e) when (e is IOException or JsonException) { return []; }
    }

    public static Settings Load()
    {
        if (File.Exists(FilePath))
        {
            try { return JsonSerializer.Deserialize<Settings>(File.ReadAllText(FilePath), Json) ?? new(); }
            catch (JsonException) { return new(); } // a hand-edit broke it: run on defaults, keep the file
        }
        var s = new Settings();
        s.Save();
        return s;
    }

    public void Save()
    {
        // Commands are only ever edited in the file, perhaps since Desk started: keep what's there.
        if (File.Exists(FilePath))
        {
            if (ReadCommands() is not { } onDisk) return; // a hand-edit in progress broke it: don't overwrite it
            Commands = [.. onDisk];
            ClaudeProjects = [.. ReadClaudeProjects()];
        }
        Directory.CreateDirectory(Folder);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(this, Json));
    }
}
