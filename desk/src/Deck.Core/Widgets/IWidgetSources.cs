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

    /// Claude Code folders: those pinned in Desk's settings, and recently used ones.
    (IReadOnlyList<string> Pinned, IReadOnlyList<string> Recent) ClaudeFolders();

    /// Opens Claude Code in a folder. Null on success, else what's wrong.
    string? StartClaude(string folder, bool resume);

    /// `cswap switch <number>`. False if it failed.
    Task<bool> CswapSwitchAsync(int number);

    /// Runs PulseAct with these arguments: its exit code, or -1 if it didn't run.
    Task<int> ActAsync(params string[] args);
}
