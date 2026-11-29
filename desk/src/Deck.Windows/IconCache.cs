using System.Collections.Concurrent;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Security.Cryptography;
using System.Text;

namespace Deck.Windows;

/// 64×64 PNG icons, keyed by a hash of the exe's (or shortcut's) path and rendered once.
public sealed class IconCache
{
    readonly ConcurrentDictionary<string, string> _paths = new();
    readonly ConcurrentDictionary<string, string> _pngs = new();

    /// First 16 hex of the SHA-1 of the lowercased path. Remembers the path for Png.
    public string KeyFor(string path)
    {
        var key = Convert.ToHexStringLower(SHA1.HashData(Encoding.UTF8.GetBytes(path.ToLowerInvariant())))[..16];
        if (path.Length > 0) _paths.TryAdd(key, path);
        return key;
    }

    /// Base64 PNG, or null for a key this laptop never listed or a file with no icon.
    public string? Png(string key)
    {
        if (_pngs.TryGetValue(key, out var png)) return png;
        if (!_paths.TryGetValue(key, out var path)) return null;
        png = Render(path);
        if (png is not null) _pngs[key] = png;
        return png;
    }

    // ponytail: one icon per exe, so every Store app shows ApplicationFrameHost's; per-window icons if that matters.
    static string? Render(string path)
    {
        try
        {
            using var icon = Icon.ExtractIcon(path, 0, 64) ?? Icon.ExtractAssociatedIcon(path);
            if (icon is null) return null;
            using var bmp = new Bitmap(64, 64, PixelFormat.Format32bppArgb);
            using (var g = Graphics.FromImage(bmp))
            {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.DrawIcon(icon, new Rectangle(0, 0, 64, 64));
            }
            using var ms = new MemoryStream();
            bmp.Save(ms, ImageFormat.Png);
            return Convert.ToBase64String(ms.ToArray());
        }
        catch (Exception)
        {
            return null; // gone, locked or not an icon source
        }
    }
}
