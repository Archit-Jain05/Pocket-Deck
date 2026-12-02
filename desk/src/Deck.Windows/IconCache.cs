using System.Collections.Concurrent;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.Security.Cryptography;
using System.Text;
using Windows.Win32;
using Windows.Win32.Foundation;
using Windows.Win32.UI.WindowsAndMessaging;

namespace Deck.Windows;

/// 256×256 PNG icons (sharp at a pinned tile's full size), keyed by a hash of the exe's (or shortcut's) path and rendered once.
public sealed class IconCache
{
    const int Size = 256;

    readonly ConcurrentDictionary<string, string> _paths = new();
    readonly ConcurrentDictionary<string, string> _pngs = new();
    readonly ConcurrentDictionary<string, bool> _noIcon = new();

    readonly ConcurrentDictionary<long, string?> _appIds = new();
    readonly ConcurrentDictionary<long, (string? Key, int Looks)> _own = new(); // windows' own icons, by window
    readonly Lazy<string?> _plain = new(PlainProgramIcon);
    const int OwnIconLooks = 10; // an app may set its window's icon a little after the window opens

    /// First 16 hex of the SHA-1 of the lowercased path. Remembers the path for Png.
    public string KeyFor(string path)
    {
        var key = Convert.ToHexStringLower(SHA1.HashData(Encoding.UTF8.GetBytes(path.ToLowerInvariant())))[..16];
        if (path.Length > 0) _paths.TryAdd(key, path);
        return key;
    }

    /// A window's app ID (cached per window), or null.
    public string? AppIdOf(long hwnd) => _appIds.GetOrAdd(hwnd, h =>
    {
        try { return ShellIcons.AppId(h) ?? ShellIcons.PackagedAppId(WindowEnumerator.ProcessId(h)); }
        catch (Exception) { return null; }
    });

    /// A window's icon as the taskbar shows it: its app's icon when it has an
    /// app ID (Edge/Chrome apps like Pinterest, Store apps), else its exe's.
    public string KeyForWindow(long hwnd, string exePath)
    {
        var shown = KeyForApp(hwnd, exePath);
        // A program whose file holds no icon of its own gets Windows' plain
        // "program" icon from that file; the taskbar shows what its window sets instead.
        if (Png(shown) is { } png && png != _plain.Value) return shown;
        return OwnIcon(hwnd) ?? shown;
    }

    string KeyForApp(long hwnd, string exePath)
    {
        if (AppIdOf(hwnd) is { } appId)
        {
            // Some app IDs aren't in the apps folder (Chrome's per-profile
            // "Chrome.UserData.Profile3"): the shell has no icon, so use the exe's.
            var key = KeyFor(ShellIcons.SourceFor(appId));
            if (Png(key) is not null) return key;
        }
        return KeyFor(exePath);
    }

    /// The icon the window itself carries (as the taskbar draws it), as a key, or null.
    string? OwnIcon(long hwnd)
    {
        var (key, looks) = _own.GetOrAdd(hwnd, (null, 0));
        if (key is not null || looks >= OwnIconLooks) return key;
        key = null;
        try
        {
            if (WindowIcon(hwnd) is { } png)
            {
                key = "w" + Convert.ToHexStringLower(SHA1.HashData(Encoding.ASCII.GetBytes(png)))[..15];
                _pngs[key] = png;
            }
        }
        catch (Exception) { }
        _own[hwnd] = (key, looks + 1);
        return key;
    }

    static unsafe string? WindowIcon(long hwnd)
    {
        var window = new HWND((nint)hwnd);
        nint handle = 0;
        foreach (var kind in new nuint[] { 1 /* ICON_BIG */, 2 /* ICON_SMALL2 */, 0 /* ICON_SMALL */ })
        {
            // asked politely: a window that doesn't answer in a moment has none to give
            if (PInvoke.SendMessageTimeout(window, PInvoke.WM_GETICON, kind, 0, SEND_MESSAGE_TIMEOUT_FLAGS.SMTO_ABORTIFHUNG, 100, out var reply) != 0 && reply != 0)
            {
                handle = (nint)reply;
                break;
            }
        }
        if (handle == 0) handle = GetClassLongPtrW((nint)hwnd, -14 /* GCLP_HICON */);
        if (handle == 0) return null;
        using var icon = Icon.FromHandle(handle); // the window's own: not ours to free
        return Draw(icon);
    }

    // Not in the generated calls: this one exists only for 64-bit builds.
    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern nint GetClassLongPtrW(nint window, int index);

    static string Draw(Icon icon)
    {
        using var bmp = new Bitmap(Size, Size, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp))
        {
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            g.DrawIcon(icon, new Rectangle(0, 0, Size, Size));
        }
        using var ms = new MemoryStream();
        bmp.Save(ms, ImageFormat.Png);
        return Convert.ToBase64String(ms.ToArray());
    }

    /// What Windows draws for a program file that has no icon: asked of an
    /// empty file of that kind, so it is the very same picture.
    static string? PlainProgramIcon()
    {
        var probe = Path.Combine(Path.GetTempPath(), "pocketdeck-icon-probe.exe");
        try
        {
            File.WriteAllBytes(probe, []);
            return Render(probe);
        }
        catch (Exception) { return null; }
        finally
        {
            try { File.Delete(probe); }
            catch (Exception) { }
        }
    }

    /// Base64 PNG, or null for a key this laptop never listed or a file with no icon.
    public string? Png(string key)
    {
        if (_pngs.TryGetValue(key, out var png)) return png;
        if (!_paths.TryGetValue(key, out var path)) return null;
        if (_noIcon.ContainsKey(key)) return null;
        png = Render(path);
        if (png is not null) _pngs[key] = png;
        else if (ShellIcons.IsShellSource(path)) _noIcon[key] = true;
        return png;
    }

    static string? Render(string path)
    {
        try
        {
            if (ShellIcons.IsShellSource(path))
            {
                using var shell = ShellIcons.Render(path, Size);
                if (shell is null) return null;
                using var ms0 = new MemoryStream();
                shell.Save(ms0, ImageFormat.Png);
                return Convert.ToBase64String(ms0.ToArray());
            }
            var (file, index) = (path, 0);
            try { (file, index) = IconSource(path); }
            catch (Exception) { } // an unreadable shortcut still has its own icon
            using var icon = (File.Exists(file) ? Icon.ExtractIcon(file, index, Size) : null) ?? Icon.ExtractAssociatedIcon(path);
            if (icon is null) return null;
            return Draw(icon);
        }
        catch (Exception)
        {
            return null; // gone, locked or not an icon source
        }
    }

    /// Where a file's icon lives: a shortcut's icon location or target, a
    /// .url's IconFile, or the file itself.
    static (string File, int Index) IconSource(string path)
    {
        if (path.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase))
        {
            dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell")!)!;
            dynamic link = shell.CreateShortcut(path);
            var location = ((string)link.IconLocation).Split(',');
            var file = Environment.ExpandEnvironmentVariables(location[0]);
            if (file.Length > 0) return (file, location.Length > 1 && int.TryParse(location[1], out var i) ? i : 0);
            return (Environment.ExpandEnvironmentVariables((string)link.TargetPath), 0);
        }
        if (path.EndsWith(".url", StringComparison.OrdinalIgnoreCase))
        {
            string? file = null;
            var index = 0;
            foreach (var line in File.ReadLines(path))
            {
                if (line.StartsWith("IconFile=", StringComparison.OrdinalIgnoreCase)) file = line["IconFile=".Length..].Trim();
                else if (line.StartsWith("IconIndex=", StringComparison.OrdinalIgnoreCase)) int.TryParse(line["IconIndex=".Length..], out index);
            }
            return (file ?? path, index);
        }
        return (path, 0);
    }
}
