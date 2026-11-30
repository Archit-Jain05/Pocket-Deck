namespace Deck.Core;

/// Finds the window a pinned app opened, so it can be maximised.
public static class LaunchMatch
{
    /// Games (Steam/Epic .url shortcuts) manage their own full screen: leave them be.
    public static bool ShouldMaximise(string appPath) => !appPath.EndsWith(".url", StringComparison.OrdinalIgnoreCase);

    /// Among the windows that appeared since the launch: the one with the
    /// app's ID (Store apps) or exe (programs); failing that, the only new
    /// window (Control Panel's shortcut names no program, and a new window
    /// isn't always given the focus), but only once [mayGuess] (a few seconds
    /// in: splash screens come and go).
    /// Null rather than a wrong guess.
    public static WinItem? Pick(string? exe, string? appId, IReadOnlyList<WinItem> newWindows, Func<long, string?> appIdOf, bool mayGuess = true)
    {
        var byId = appId is null ? null : newWindows.FirstOrDefault(w => appIdOf(w.Hwnd) == appId);
        if (byId is not null) return byId;
        var byExe = exe is null ? null : newWindows.FirstOrDefault(w => w.Exe.Equals(exe, StringComparison.OrdinalIgnoreCase));
        if (byExe is not null) return byExe;
        return mayGuess && newWindows is [var only] ? only : null;
    }
}
