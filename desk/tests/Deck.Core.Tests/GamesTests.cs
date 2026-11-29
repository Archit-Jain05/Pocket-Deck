namespace Deck.Core.Tests;

public class GamesTests
{
    static string Fixture(string name) => File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "fixtures", name));

    [Fact] public void Steam_library_folders_are_read_from_the_vdf() => Assert.Equal(
        [@"C:\Program Files (x86)\Steam\steamapps\common", @"D:\SteamLibrary\steamapps\common"],
        SteamLibrary.GameFolders(Fixture("libraryfolders.vdf")));

    [Fact] public void Epic_install_location_is_read() {
        Assert.Equal(@"D:\Epic Games\Fortnite", EpicManifests.InstallLocation(Fixture("epic.item")));
        Assert.Null(EpicManifests.InstallLocation("{}"));
        Assert.Null(EpicManifests.InstallLocation("not json"));
    }

    // ---- GameDetector

    static readonly DateTimeOffset T0 = DateTimeOffset.Parse("2026-11-29T20:00:00Z");
    const string Steam = @"D:\SteamLibrary\steamapps\common";
    const string Cs2 = @"D:\SteamLibrary\steamapps\common\Counter-Strike Global Offensive\game\bin\win64\cs2.exe";
    const string Chrome = @"C:\Program Files\Google\Chrome\Application\chrome.exe";
    const string Indie = @"C:\Games\Indie\indie.exe";

    static GameDetector Detector(string[]? always = null, string[]? never = null) => new(new GameRules(
        [Steam],
        new HashSet<string>(always ?? []),
        new HashSet<string>(GameRules.DefaultNever.Concat(never ?? []))));

    static GameSample At(double seconds, int pid, string exe, bool full = false, double? gpu = null, int[]? running = null) =>
        new(T0.AddSeconds(seconds), pid, exe, full, gpu, new HashSet<int>(running ?? [pid]));

    [Fact] public void A_game_in_a_steam_folder_starts_after_three_seconds_not_before() {
        var d = Detector();
        Assert.Null(d.Sample(At(0, 10, Cs2)));
        Assert.Null(d.Sample(At(1, 10, Cs2)));
        Assert.Null(d.Sample(At(2.9, 10, Cs2)));
        Assert.Equal(new GameEvent("started", "cs2", 10), d.Sample(At(3, 10, Cs2)));
        Assert.Null(d.Sample(At(4, 10, Cs2))); // once
    }

    [Fact] public void Leaving_before_three_seconds_starts_the_clock_again() {
        var d = Detector();
        d.Sample(At(0, 10, Cs2));
        d.Sample(At(2, 20, Chrome, running: [10, 20]));
        Assert.Null(d.Sample(At(3, 10, Cs2)));
        Assert.Null(d.Sample(At(5.5, 10, Cs2)));
        Assert.NotNull(d.Sample(At(6, 10, Cs2)));
    }

    [Fact] public void A_browser_filling_the_screen_is_never_a_game() {
        var d = Detector();
        for (var s = 0; s <= 10; s++) Assert.Null(d.Sample(At(s, 30, Chrome, full: true, gpu: 95)));
    }

    [Fact] public void An_unknown_full_screen_app_with_a_busy_GPU_counts() {
        var d = Detector();
        d.Sample(At(0, 40, Indie, full: true, gpu: 80));
        Assert.Equal(new GameEvent("started", "indie", 40), d.Sample(At(3, 40, Indie, full: true, gpu: 60)));
    }

    [Fact] public void The_same_app_with_an_idle_GPU_does_not() {
        var d = Detector();
        for (var s = 0; s <= 10; s++) Assert.Null(d.Sample(At(s, 40, Indie, full: true, gpu: 59)));
        Assert.Null(d.Sample(At(11, 40, Indie, full: true, gpu: null)));
    }

    [Fact] public void Alt_tabbing_out_does_not_end_the_game() {
        var d = Detector();
        d.Sample(At(0, 10, Cs2));
        d.Sample(At(3, 10, Cs2));
        for (var s = 4; s < 20; s++) Assert.Null(d.Sample(At(s, 30, Chrome, running: [10, 30])));
    }

    [Fact] public void The_game_ends_when_its_process_exits() {
        var d = Detector();
        d.Sample(At(0, 10, Cs2));
        d.Sample(At(3, 10, Cs2));
        Assert.Equal(new GameEvent("ended", "cs2", 10), d.Sample(At(9, 30, Chrome, running: [30])));
        Assert.Null(d.Sample(At(10, 30, Chrome, running: [30])));
    }

    [Fact] public void Always_games_wins_without_full_screen_never_games_wins_over_a_steam_folder() {
        var always = Detector(always: ["indie.exe"]);
        always.Sample(At(0, 40, Indie));
        Assert.NotNull(always.Sample(At(3, 40, Indie)));

        var never = Detector(never: ["cs2.exe"]);
        never.Sample(At(0, 10, Cs2));
        Assert.Null(never.Sample(At(3, 10, Cs2)));
    }

    [Fact] public void Only_one_game_at_a_time() {
        var d = Detector(always: ["indie.exe"]);
        d.Sample(At(0, 10, Cs2));
        d.Sample(At(3, 10, Cs2));
        for (var s = 4; s < 12; s++) Assert.Null(d.Sample(At(s, 40, Indie, running: [10, 40])));
        Assert.Equal("ended", d.Sample(At(12, 40, Indie, running: [40]))!.State);
        d.Sample(At(13, 40, Indie, running: [40]));
        Assert.Equal(new GameEvent("started", "indie", 40), d.Sample(At(16, 40, Indie, running: [40])));
    }

    [Fact] public void Marking_a_running_game_as_not_a_game_ends_it() {
        var d = Detector();
        d.Sample(At(0, 10, Cs2));
        d.Sample(At(3, 10, Cs2));
        d.Rules = d.Rules with { NeverGames = new HashSet<string>(GameRules.DefaultNever) { "cs2.exe" } };
        Assert.Equal(new GameEvent("ended", "cs2", 10), d.Sample(At(4, 10, Cs2)));
        Assert.Null(d.Sample(At(8, 10, Cs2)));
    }

    [Fact] public void Exe_names_match_whatever_their_case() {
        var d = Detector(never: ["CS2.EXE"]);
        d.Sample(At(0, 10, Cs2));
        Assert.Null(d.Sample(At(3, 10, Cs2)));
    }
}
