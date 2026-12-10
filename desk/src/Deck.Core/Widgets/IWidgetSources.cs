namespace Deck.Core;

/// What the widget pages read from the laptop, and the one program they run.
public interface IWidgetSources
{
    /// A value under HKCU\Software\Pulse, or null.
    string? Read(string name);

    /// Pulse's helper (PulseTemps) is running, so what it publishes is current.
    bool PulseRunning { get; }

    /// PulseAct.exe is there.
    bool CanAct { get; }

    /// Level is null on a machine without a battery.
    (int? Level, bool OnAc) LaptopBattery();

    /// The output of `cswap list --json`, or null if it can't be run.
    Task<string?> CswapAsync();

    /// Claude Code's saved sessions, most recently used first.
    IReadOnlyList<ClaudeSession> ClaudeSessions();

    /// Opens Claude Code in a folder, reopening session [resume] if given. Null on success, else what's wrong.
    string? StartClaude(string folder, string? resume);

    /// Moves session [id]'s saved conversation to the Recycle Bin. Null on success, else what's wrong.
    string? DeleteClaude(string id);

    /// The GitHub CLI's reply to GitHubParser.Query, or null if it can't be had.
    Task<string?> GitHubAsync();

    /// Opens a web page in the user's browser.
    void OpenPage(string url);

    /// `cswap switch <number>`. False if it failed.
    Task<bool> CswapSwitchAsync(int number);

    /// Runs PulseAct with these arguments: its exit code, or -1 if it didn't run.
    Task<int> ActAsync(params string[] args);
}
