using System.Text.Json;

namespace Desk;

/// %AppData%\PocketDeck\settings.json. Created with defaults on first run.
public sealed class Settings
{
    public string AdbPath { get; set; } = "";
    public List<string> AlwaysGames { get; set; } = [];
    public List<string> NeverGames { get; set; } = [];
    public string PresentMonPath { get; set; } = "";

    public static string Folder { get; } =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "PocketDeck");

    static string FilePath => Path.Combine(Folder, "settings.json");
    static readonly JsonSerializerOptions Json = new() { WriteIndented = true };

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
        Directory.CreateDirectory(Folder);
        File.WriteAllText(FilePath, JsonSerializer.Serialize(this, Json));
    }
}
