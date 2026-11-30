using System.Security.Cryptography;
using System.Text;

namespace Deck.Core;

public sealed record AppEntry(string Id, string Name, string Path);

/// The apps a phone may launch: Start-menu shortcuts and Store apps, one per name.
public static class AppCatalog
{
    static readonly string[] Left = ["uninstall", "readme", "help"];
    const string AppsFolder = @"shell:AppsFolder\";

    /// Shortcut ids: first 12 hex of the SHA-1 of the lowercased path
    /// relative to its root; a name in both menus keeps the user's own.
    /// Store apps ([store]: name and app ID) open through the shell's apps
    /// folder; a shortcut of the same name wins. Sorted by name.
    public static IReadOnlyList<AppEntry> Build(IEnumerable<(string root, string path)> shortcuts, string userRoot, IEnumerable<(string name, string appId)>? store = null)
    {
        var fromShortcuts = shortcuts
            .Select(s => (s.root, entry: new AppEntry(Hash(Path.GetRelativePath(s.root, s.path)), Path.GetFileNameWithoutExtension(s.path), s.path)))
            .GroupBy(s => s.entry.Name, StringComparer.OrdinalIgnoreCase)
            .Select(g => g.OrderByDescending(s => string.Equals(s.root, userRoot, StringComparison.OrdinalIgnoreCase)).First().entry)
            .ToList();
        var names = fromShortcuts.Select(e => e.Name).ToHashSet(StringComparer.OrdinalIgnoreCase);
        var fromStore = (store ?? [])
            .Where(s => !names.Contains(s.name))
            .DistinctBy(s => s.name, StringComparer.OrdinalIgnoreCase)
            .Select(s => new AppEntry(Hash("app:" + s.appId), s.name, AppsFolder + s.appId));
        return
        [
            .. fromShortcuts.Concat(fromStore)
                .Where(e => !Left.Any(word => e.Name.Contains(word, StringComparison.OrdinalIgnoreCase)))
                .OrderBy(e => e.Name, StringComparer.OrdinalIgnoreCase),
        ];
    }

    public static AppEntry? Find(IReadOnlyList<AppEntry> all, string id) => all.FirstOrDefault(a => a.Id == id);

    internal static string Hash(string s) => Convert.ToHexStringLower(SHA1.HashData(Encoding.UTF8.GetBytes(s.ToLowerInvariant())))[..12];
}
