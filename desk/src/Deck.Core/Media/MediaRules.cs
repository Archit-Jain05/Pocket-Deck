using System.Security.Cryptography;
using System.Text;

namespace Deck.Core;

/// The now-playing rules that need no Windows.
public static class MediaRules
{
    /// The longest side of the artwork sent to the phone: even an uncompressed
    /// PNG this size fits in one protocol line.
    public const int ArtSide = 384;

    /// Titles and artists are cut to this (a web page can set any title).
    public const int MaxText = 200;

    // The ids Windows reports that don't read as a name.
    static readonly Dictionary<string, string> Apps = new(StringComparer.OrdinalIgnoreCase)
    {
        ["chrome"] = "Chrome",
        ["msedge"] = "Edge",
        ["firefox"] = "Firefox",
        ["308046B0AF4A39CB"] = "Firefox", // Firefox's id is a hash of where it's installed
        ["vlc"] = "VLC",
    };

    /// A readable app name from an app user model id: "Spotify.exe",
    /// "Publisher.App_hash!Entry", "MSEdge"...
    public static string AppName(string id)
    {
        var name = id[(id.LastIndexOfAny(['!', '\\', '/']) + 1)..];
        if (name.EndsWith(".exe", StringComparison.OrdinalIgnoreCase)) name = name[..^4];
        if (Apps.TryGetValue(name, out var known)) return known;
        name = name[(name.LastIndexOf('.') + 1)..];
        return name.Length == 0 ? "" : char.ToUpperInvariant(name[0]) + name[1..];
    }

    /// Where playback is now: apps report a position now and then, so add the
    /// time since. A duration of 0 means unknown (a live stream).
    public static double PositionNow(double position, TimeSpan age, bool playing, double rate, double duration)
    {
        if (playing && age > TimeSpan.Zero) position += age.TotalSeconds * rate;
        return duration > 0 ? Math.Clamp(position, 0, duration) : Math.Max(position, 0);
    }

    public static double ClampSeek(double position, double duration) => Math.Clamp(position, 0, Math.Max(duration, 0));

    public static (uint Width, uint Height) ArtSize(uint width, uint height)
    {
        var scale = Math.Min(1.0, (double)ArtSide / Math.Max(Math.Max(width, height), 1));
        return ((uint)Math.Max(1, Math.Round(width * scale)), (uint)Math.Max(1, Math.Round(height * scale)));
    }

    public static string Trim(string text)
    {
        if (text.Length <= MaxText) return text;
        return text[..(char.IsHighSurrogate(text[MaxText - 1]) ? MaxText - 1 : MaxText)];
    }

    public static string ArtKey(byte[] png) => "art:" + Convert.ToHexStringLower(SHA256.HashData(png))[..16];

    /// The `icon` message carrying the artwork, or null if it wouldn't fit in a line.
    public static Icon? ArtMessage(string key, byte[] png)
    {
        if (png.Length > LineFramer.MaxLine) return null;
        var icon = new Icon(key, Convert.ToBase64String(png));
        return Encoding.UTF8.GetByteCount(Protocol.Serialize(icon)) <= LineFramer.MaxLine ? icon : null;
    }
}
