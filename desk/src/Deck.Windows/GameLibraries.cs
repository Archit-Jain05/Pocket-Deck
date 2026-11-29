using Deck.Core;
using Microsoft.Win32;

namespace Deck.Windows;

public static class GameLibraries
{
    /// Every Steam library's steamapps\common and every Epic game's folder.
    public static IReadOnlyList<string> Folders()
    {
        var folders = new List<string>();
        try
        {
            using var key = Registry.CurrentUser.OpenSubKey(@"Software\Valve\Steam");
            if (key?.GetValue("SteamPath") is string steam)
            {
                var vdf = Path.Combine(steam.Replace('/', '\\'), "steamapps", "libraryfolders.vdf");
                if (File.Exists(vdf)) folders.AddRange(SteamLibrary.GameFolders(File.ReadAllText(vdf)));
            }
        }
        catch (Exception) { } // no Steam, or unreadable

        try
        {
            var manifests = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonApplicationData), "Epic", "EpicGamesLauncher", "Data", "Manifests");
            if (Directory.Exists(manifests))
                foreach (var item in Directory.EnumerateFiles(manifests, "*.item"))
                    if (EpicManifests.InstallLocation(File.ReadAllText(item)) is { Length: > 0 } location)
                        folders.Add(location);
        }
        catch (Exception) { } // no Epic, or unreadable

        return [.. folders.Distinct(StringComparer.OrdinalIgnoreCase)];
    }
}
