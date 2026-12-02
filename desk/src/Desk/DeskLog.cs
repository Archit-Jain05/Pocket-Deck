namespace Desk;

/// %AppData%\PocketDeck\desk.log: a few lines about what Desk could and couldn't start, kept small.
static class DeskLog
{
    static readonly object Gate = new();

    public static void Line(string text)
    {
        try
        {
            lock (Gate)
            {
                var path = Path.Combine(Settings.Folder, "desk.log");
                Directory.CreateDirectory(Settings.Folder);
                if (File.Exists(path) && new FileInfo(path).Length > 64 * 1024) File.Delete(path);
                File.AppendAllText(path, $"{DateTime.Now:yyyy-MM-dd HH:mm:ss} {text}{Environment.NewLine}");
            }
        }
        catch (Exception e) when (e is IOException or UnauthorizedAccessException) { }
    }
}
