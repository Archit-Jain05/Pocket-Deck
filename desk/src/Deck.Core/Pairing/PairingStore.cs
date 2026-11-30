using System.Buffers.Text;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;

namespace Deck.Core;

/// Paired devices, kept as { device, sha256 } in a JSON file. Pairing is only
/// possible while opened from the tray: 120 s, one device, five tries.
public sealed class PairingStore(string path, TimeProvider clock)
{
    public static readonly TimeSpan CodeLife = TimeSpan.FromSeconds(120);
    public const int MaxTries = 5;

    sealed record Entry(string Device, string Sha256);

    readonly Lock _gate = new();
    readonly List<Entry> _entries = Load(path);
    string? _code;
    DateTimeOffset _openedAt;
    int _misses;

    public string Open()
    {
        lock (_gate)
        {
            _code = RandomNumberGenerator.GetInt32(1_000_000).ToString("D6");
            _openedAt = clock.GetUtcNow();
            _misses = 0;
            return _code;
        }
    }

    public bool IsOpen { get { lock (_gate) return OpenNow(); } }

    /// Until the code stops working; zero once pairing is closed.
    public TimeSpan TimeLeft
    {
        get { lock (_gate) return OpenNow() ? CodeLife - (clock.GetUtcNow() - _openedAt) : TimeSpan.Zero; }
    }

    /// Cancels pairing: the code stops working now.
    public void Close()
    {
        lock (_gate) _code = null;
    }

    bool OpenNow() => _code is not null && clock.GetUtcNow() - _openedAt < CodeLife;

    /// The new token, or null. Always null while pairing is closed.
    public string? TryPair(string code, string device)
    {
        lock (_gate)
        {
            if (!OpenNow()) return null;
            if (!CryptographicOperations.FixedTimeEquals(Encoding.UTF8.GetBytes(code), Encoding.UTF8.GetBytes(_code!)))
            {
                if (++_misses >= MaxTries) _code = null;
                return null;
            }
            _code = null;
            var token = Base64Url.EncodeToString(RandomNumberGenerator.GetBytes(32));
            _entries.Add(new Entry(device, Hash(token)));
            Save();
            return token;
        }
    }

    public bool IsKnown(string token)
    {
        var hash = Encoding.ASCII.GetBytes(Hash(token));
        lock (_gate)
            return _entries.Any(e => CryptographicOperations.FixedTimeEquals(Encoding.ASCII.GetBytes(e.Sha256), hash));
    }

    static string Hash(string token) => Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(token)));

    static readonly JsonSerializerOptions Json = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase, WriteIndented = true };

    static List<Entry> Load(string path)
    {
        if (!File.Exists(path)) return [];
        try
        {
            return JsonSerializer.Deserialize<List<Entry>>(File.ReadAllText(path), Json) ?? [];
        }
        catch (JsonException)
        {
            // Damaged: start with no pairings (devices pair again) rather than never starting. Keep it aside.
            File.Move(path, path + ".damaged", overwrite: true);
            return [];
        }
    }

    void Save()
    {
        Directory.CreateDirectory(Path.GetDirectoryName(Path.GetFullPath(path))!);
        var tmp = path + ".tmp";
        File.WriteAllText(tmp, JsonSerializer.Serialize(_entries, Json));
        File.Move(tmp, path, overwrite: true);
    }
}
