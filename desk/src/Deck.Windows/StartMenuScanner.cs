namespace Deck.Windows;

/// Every .lnk and .url in the common and the user's Start menu.
public sealed class StartMenuScanner
{
    public static string UserRoot => Environment.GetFolderPath(Environment.SpecialFolder.Programs);
    public static string CommonRoot => Environment.GetFolderPath(Environment.SpecialFolder.CommonPrograms);

    public IEnumerable<(string root, string path)> Scan()
    {
        var options = new EnumerationOptions { RecurseSubdirectories = true, IgnoreInaccessible = true };
        foreach (var root in new[] { CommonRoot, UserRoot }.Where(Directory.Exists))
            foreach (var f in Directory.EnumerateFiles(root, "*", options))
                if (f.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase) || f.EndsWith(".url", StringComparison.OrdinalIgnoreCase))
                    yield return (root, f);
    }
}
