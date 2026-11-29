using System.Security.Cryptography;
using System.Text;

namespace Deck.Core;

public sealed record AppEntry(string Id, string Name, string Path);

/// The apps a phone may launch: Start-menu shortcuts, one per name.
public static class AppCatalog
{
    static readonly string[] Left = ["uninstall", "readme", "help"];

    /// Id: first 12 hex of the SHA-1 of the lowercased path relative to its
    /// root. A name in both menus keeps the user's own. Sorted by name.
    public static IReadOnlyList<AppEntry> Build(IEnumerable<(string root, string path)> shortcuts, string userRoot) =>
    [
        .. shortcuts
            .Select(s => (s.root, entry: new AppEntry(Id(s.root, s.path), System.IO.Path.GetFileNameWithoutExtension(s.path), s.path)))
            .Where(s => !Left.Any(word => s.entry.Name.Contains(word, StringComparison.OrdinalIgnoreCase)))
            .GroupBy(s => s.entry.Name, StringComparer.OrdinalIgnoreCase)
            .Select(g => g.OrderByDescending(s => string.Equals(s.root, userRoot, StringComparison.OrdinalIgnoreCase)).First().entry)
            .OrderBy(e => e.Name, StringComparer.OrdinalIgnoreCase),
    ];

    public static AppEntry? Find(IReadOnlyList<AppEntry> all, string id) => all.FirstOrDefault(a => a.Id == id);

    static string Id(string root, string path) =>
        Convert.ToHexStringLower(SHA1.HashData(Encoding.UTF8.GetBytes(System.IO.Path.GetRelativePath(root, path).ToLowerInvariant())))[..12];
}
