namespace Deck.Core;

/// What counts as a game. Exe names are matched case-insensitively.
public sealed record GameRules(IReadOnlyList<string> GameFolders, IReadOnlySet<string> AlwaysGames, IReadOnlySet<string> NeverGames)
{
    /// Browsers, players and the shell: never a game, however busy the GPU.
    public static readonly IReadOnlySet<string> DefaultNever = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
    {
        "chrome.exe", "msedge.exe", "firefox.exe", "brave.exe", "opera.exe", "vlc.exe", "mpc-hc64.exe", "potplayermini64.exe",
        "explorer.exe", "applicationframehost.exe", "obs64.exe", "discord.exe", "spotify.exe",
    };
}

/// GpuLoad is 0..100, the same as Stats.Gpu and Nvml.GpuLoad().
public sealed record GameSample(DateTimeOffset At, int ForegroundPid, string ForegroundExePath, bool CoversMonitor, double? GpuLoad, IReadOnlySet<int> RunningPids);

public sealed record GameEvent(string State, string Name, int Pid);

/// Fed a sample every second; says when a game starts and ends.
public sealed class GameDetector(GameRules rules)
{
    static readonly TimeSpan Settle = TimeSpan.FromSeconds(3);

    public GameRules Rules { get; set; } = rules;

    (int Pid, string Exe, string Name)? _game;
    (int Pid, DateTimeOffset Since)? _candidate;

    public GameEvent? Sample(GameSample s)
    {
        if (_game is { } g)
        {
            // Ends when its process exits, or once marked "Not a game". Losing the foreground doesn't end it.
            if (s.RunningPids.Contains(g.Pid) && !Contains(Rules.NeverGames, g.Exe)) return null;
            _game = null;
            _candidate = null;
            return new GameEvent("ended", g.Name, g.Pid);
        }

        if (!IsCandidate(s))
        {
            _candidate = null;
            return null;
        }
        if (_candidate?.Pid != s.ForegroundPid)
        {
            _candidate = (s.ForegroundPid, s.At);
            return null;
        }
        if (s.At - _candidate.Value.Since < Settle) return null;

        var exe = Path.GetFileName(s.ForegroundExePath);
        _game = (s.ForegroundPid, exe, Path.GetFileNameWithoutExtension(exe));
        _candidate = null;
        return new GameEvent("started", _game.Value.Name, s.ForegroundPid);
    }

    bool IsCandidate(GameSample s)
    {
        var exe = Path.GetFileName(s.ForegroundExePath);
        if (exe.Length == 0 || Contains(Rules.NeverGames, exe)) return false;
        return Rules.GameFolders.Any(f => s.ForegroundExePath.StartsWith(f.TrimEnd('\\') + '\\', StringComparison.OrdinalIgnoreCase))
            || Contains(Rules.AlwaysGames, exe)
            || (s.CoversMonitor && s.GpuLoad >= 60);
    }

    static bool Contains(IReadOnlySet<string> names, string exe) =>
        names.Contains(exe) || names.Any(n => n.Equals(exe, StringComparison.OrdinalIgnoreCase));
}
