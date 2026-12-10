using System.Windows.Forms;
using Deck.Core;
using Microsoft.Win32;

namespace Deck.Windows;

/// The widget pages' data on this laptop: the user's Rainmeter "Pulse" skins
/// (their registry values and PulseAct.exe), the battery and cswap.
public sealed class PulseSources : IWidgetSources
{
    // ponytail: the default Rainmeter skins folder only; add a settings.json path if the skins move.
    static readonly string PulseAct = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.MyDocuments),
        @"Rainmeter\Skins\Pulse\@Resources\PulseTemps\PulseAct.exe");

    public string? Read(string name)
    {
        using var key = Registry.CurrentUser.OpenSubKey(@"Software\Pulse");
        return key?.GetValue(name)?.ToString();
    }

    public bool PulseRunning
    {
        get
        {
            try
            {
                if (!Mutex.TryOpenExisting(@"Local\PulseTemps", out var running)) return false;
                running.Dispose();
                return true;
            }
            catch (UnauthorizedAccessException) { return true; } // it's there, just not ours to open
        }
    }

    public bool CanAct => File.Exists(PulseAct);

    public (int? Level, bool OnAc) LaptopBattery()
    {
        var power = SystemInformation.PowerStatus;
        // Over 1 means "unknown".
        int? level = power.BatteryLifePercent <= 1 && !power.BatteryChargeStatus.HasFlag(BatteryChargeStatus.NoSystemBattery)
            ? (int)Math.Round(power.BatteryLifePercent * 100) : null;
        return (level, power.PowerLineStatus == PowerLineStatus.Online);
    }

    /// A program on PATH or in ~/.local/bin (where cswap and claude install).
    static string? Find(string name) => (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';', StringSplitOptions.RemoveEmptyEntries)
        .Append(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), @".local\bin"))
        .Select(f => Path.Combine(f, name)).FirstOrDefault(File.Exists);

    public async Task<string?> CswapAsync() =>
        Find("cswap.exe") is { } exe ? (await UserProcess.RunAsync(exe, ["list", "--json"], TimeSpan.FromSeconds(45)))?.Output : null;

    public async Task<bool> CswapSwitchAsync(int number) =>
        Find("cswap.exe") is { } exe
        && await UserProcess.RunAsync(exe, ["switch", number.ToString(System.Globalization.CultureInfo.InvariantCulture), "--json"], TimeSpan.FromSeconds(45)) is { Exit: 0 };

    public async Task<string?> GitHubAsync() =>
        (Find("gh.exe") ?? Installed(@"GitHub CLI\gh.exe")) is { } gh
        && await UserProcess.RunAsync(gh, ["api", "graphql", "-f", "query=" + GitHubParser.Query], TimeSpan.FromSeconds(45)) is { Exit: 0 } r ? r.Output : null;

    public void OpenPage(string url) => Launcher.Open(url);

    public IReadOnlyList<ClaudeSession> ClaudeSessions() => ClaudeSource.Sessions();

    public string? StartClaude(string folder, string? resume) => ClaudeSource.Start(folder, resume, Find("claude.exe"),
        Find("pwsh.exe") ?? Installed(@"PowerShell\7\pwsh.exe"));

    public string? DeleteClaude(string id) => ClaudeSource.Delete(id);

    static string? Installed(string under) =>
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), under) is var p && File.Exists(p) ? p : null;

    public async Task<int> ActAsync(params string[] args) =>
        CanAct && await UserProcess.RunAsync(PulseAct, args, TimeSpan.FromSeconds(20)) is { } result ? result.Exit : -1;
}
