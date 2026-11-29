using System.Text.RegularExpressions;

namespace Deck.Core;

public static partial class SteamLibrary
{
    /// Each library's `<path>\steamapps\common`, from libraryfolders.vdf.
    public static IReadOnlyList<string> GameFolders(string libraryFoldersVdf) =>
        [.. PathEntry().Matches(libraryFoldersVdf).Select(m => Path.Combine(m.Groups[1].Value.Replace(@"\\", @"\"), "steamapps", "common"))];

    [GeneratedRegex("\"path\"\\s+\"([^\"]+)\"")]
    private static partial Regex PathEntry();
}
