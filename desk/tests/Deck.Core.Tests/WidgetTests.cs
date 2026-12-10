using Microsoft.Extensions.Time.Testing;

namespace Deck.Core.Tests;

sealed class FakeSources : IWidgetSources
{
    public Dictionary<string, string> Registry { get; } = [];
    public bool PulseRunning { get; set; } = true;
    public bool CanAct { get; set; } = true;
    public (int? Level, bool OnAc) Laptop { get; set; } = (80, true);
    public string? Cswap { get; set; }
    public int CswapRuns, Reads;
    public int ActExit;
    public List<string[]> Acts { get; } = [];

    public string? GitHub;
    public int GitHubRuns;
    public List<string> Opened { get; } = [];
    public Task<string?> GitHubAsync() { GitHubRuns++; return Task.FromResult(GitHub); }
    public void OpenPage(string url) => Opened.Add(url);
    public List<ClaudeSession> Sessions { get; } = [];
    public List<(string, string?)> Started { get; } = [];
    public string? StartProblem;
    public List<int> Switched { get; } = [];
    public bool SwitchWorks = true;
    public IReadOnlyList<ClaudeSession> ClaudeSessions() => [.. Sessions];
    public string? StartClaude(string folder, string? resume) { if (StartProblem is null) Started.Add((folder, resume)); return StartProblem; }
    public string? DeleteProblem;
    public string? DeleteClaude(string id) { if (DeleteProblem is null) Sessions.RemoveAll(s => s.Id == id); return DeleteProblem; }
    public Task<bool> CswapSwitchAsync(int number) { if (SwitchWorks) Switched.Add(number); return Task.FromResult(SwitchWorks); }

    public string? Read(string name) { Reads++; return Registry.GetValueOrDefault(name); }
    public (int? Level, bool OnAc) LaptopBattery() => Laptop;
    public Task<string?> CswapAsync() { CswapRuns++; return Task.FromResult(Cswap); }
    public Task<int> ActAsync(params string[] args) { Acts.Add(args); return Task.FromResult(ActExit); }

    /// Records as PulseTemps writes them: fields by \x1F, records by \x1E.
    public static string Records(params string[][] rows) => string.Join('\x1E', rows.Select(r => string.Join('\x1F', r)));

    public FakeSources WithToDo()
    {
        Registry["ToDoLists"] = Records(["L1", "Tasks", "2", "1"], ["L2", "Shop", "0", "0"]);
        Registry["ToDo"] = Records(["Plain", "L1", "2026-12-02", "1", "T1", "0"], ["Weekly", "L1", "", "0", "T2", "1"]);
        Registry["ToDoDone"] = Records(["Old", "L1", "T9"]);
        Registry["ToDoSynced"] = "1796000000";
        return this;
    }
}

public class AiLimitsTests
{
    const string Json = """
        {"schemaVersion":1,"accounts":[
         {"number":1,"email":"sam@example.com","organizationName":"Secret Org","organizationUuid":"u-1","active":true,"usageStatus":"ok",
          "usage":{"fiveHour":{"pct":39.0,"resetsAt":"2026-12-01T00:49:59.523357+00:00"},"sevenDay":{"pct":13.0}}},
         {"number":2,"email":"alex@example.com","active":false,"usageStatus":"expired","usage":{"fiveHour":{"pct":5}}}
        ]}
        """;

    [Fact] public void Reads_each_account() {
        var m = AiLimitsParser.Parse(Json);
        Assert.True(m.Available);
        Assert.Equal("sam", m.Accounts[0].Name);
        Assert.True(m.Accounts[0].Active);
        Assert.Equal(new AiWindow(39, DateTimeOffset.Parse("2026-12-01T00:49:59+00:00").ToUnixTimeSeconds()), m.Accounts[0].FiveHour);
        Assert.Equal(new AiWindow(13, null), m.Accounts[0].Week);
        Assert.Null(m.Accounts[1].FiveHour); // not "ok": no figures
    }

    [Fact] public void Sends_nothing_the_widget_does_not_show() {
        var line = Protocol.Serialize(AiLimitsParser.Parse(Json));
        foreach (var secret in new[] { "@", "example.com", "Secret Org", "u-1", "schemaVersion" }) Assert.DoesNotContain(secret, line);
    }

    [Fact] public void At_most_four_accounts() {
        var json = "{\"accounts\":[" + string.Join(',', Enumerable.Range(1, 6).Select(i => $"{{\"email\":\"a{i}@x.y\"}}")) + "]}";
        Assert.Equal(4, AiLimitsParser.Parse(json).Accounts.Count);
    }

    [Theory] [InlineData(null)] [InlineData("")] [InlineData("not json")] [InlineData("[1]")] [InlineData("{}")]
    public void Unreadable_output_is_unavailable(string? json) => Assert.False(AiLimitsParser.Parse(json).Available);

    [Fact] public void Odd_field_types_are_skipped() {
        var m = AiLimitsParser.Parse("""{"accounts":[{"email":7,"usageStatus":"ok","usage":{"fiveHour":{"pct":"x","resetsAt":3}}},9]}""");
        Assert.Equal("account", Assert.Single(m.Accounts).Name);
        Assert.Null(m.Accounts[0].FiveHour);
    }
}

public class BatteryListTests
{
    [Fact] public void Laptop_first_then_devices() {
        var list = new BatteryList();
        var m = list.Read(new FakeSources { Registry = { ["Devices"] = "Buds|60|earbuds|0;S25|91|phone|1;broken|x" } });
        Assert.True(m.Pulse);
        Assert.Equal([new("This laptop", 80, "laptop", true), new("Buds", 60, "earbuds", false), new("S25", 91, "phone", true)], m.Items);
    }

    [Fact] public void Devices_stay_in_the_order_they_connected() {
        var list = new BatteryList();
        var src = new FakeSources { Registry = { ["Devices"] = "S25|91|phone|0" } };
        list.Read(src);
        src.Registry["Devices"] = "Buds|60|earbuds|0;S25|90|phone|0";
        Assert.Equal(["This laptop", "S25", "Buds"], list.Read(src).Items.Select(i => i.Name));
        src.Registry["Devices"] = "Buds|60|earbuds|0";
        Assert.Equal(["This laptop", "Buds"], list.Read(src).Items.Select(i => i.Name));
    }

    [Fact] public void At_most_eight_tiles() {
        var devices = string.Join(';', Enumerable.Range(1, 12).Select(i => $"D{i:00}|50|other|0"));
        Assert.Equal(8, new BatteryList().Read(new FakeSources { Registry = { ["Devices"] = devices } }).Items.Count);
    }

    [Fact] public void Without_Pulse_only_the_laptop() {
        var never = new BatteryList().Read(new FakeSources());
        Assert.False(never.Pulse);
        Assert.Single(never.Items);
        // stale values left behind by a stopped helper aren't shown
        var stopped = new BatteryList().Read(new FakeSources { PulseRunning = false, Registry = { ["Devices"] = "S25|91|phone|0" } });
        Assert.False(stopped.Pulse);
        Assert.Single(stopped.Items);
    }
}

public class TodoModelTests
{
    readonly FakeTimeProvider _clock = new(DateTimeOffset.Parse("2026-12-01T12:00:00Z"));
    readonly FakeSources _src = new FakeSources().WithToDo();
    TodoModel Model() => new(_src, _clock);

    static string[] Titles(TodoState s, bool done) => [.. s.Tasks.Where(t => t.Done == done).Select(t => t.Title)];

    [Fact] public void Lists_tasks_and_completed_ones() {
        var s = Model().Read();
        Assert.True(s.Pulse);
        Assert.Equal([new("L1", "Tasks", true), new("L2", "Shop", false)], s.Lists);
        Assert.Equal(new TodoTask("T1", "L1", "Plain", "2026-12-02", true, false, false), s.Tasks[0]);
        Assert.True(s.Tasks[1].Repeating);
        Assert.Equal(["Old"], Titles(s, done: true));
        Assert.Equal(1796000000, s.Synced);
        Assert.Equal(0, s.Pending);
    }

    [Theory] [InlineData(false)] [InlineData(true)]
    public void Without_Pulse_it_says_so(bool hasData) {
        var src = hasData ? new FakeSources { CanAct = false }.WithToDo() : new FakeSources();
        var s = new TodoModel(src, _clock).Read();
        Assert.False(s.Pulse);
        Assert.Empty(s.Tasks);
    }

    [Fact] public void A_queued_tick_shows_as_completed() {
        var model = Model();
        model.Read(); // the title is known from before
        _src.Registry["ToDoPending"] = "T1";
        _src.Registry["ToDo"] = FakeSources.Records(["Weekly", "L1", "", "0", "T2", "1"]); // PulseTemps leaves it out
        var s = model.Read();
        Assert.Equal(["Plain", "Old"], Titles(s, done: true));
        Assert.Equal(1, s.Pending);
    }

    [Fact] public void A_tick_shows_at_once_then_the_data_wins() {
        var model = Model();
        model.Read();
        model.Mark("T1", done: true);
        Assert.Equal(["Plain", "Old"], Titles(model.Read(), done: true));
        Assert.Equal(["Weekly"], Titles(model.Read(), done: false));
        _clock.Advance(TimeSpan.FromSeconds(11));
        Assert.Equal(["Plain", "Weekly"], Titles(model.Read(), done: false));
    }

    [Fact] public void A_reopened_task_goes_back_on_top_and_waits_for_the_data() {
        _src.Registry["ToDoReopening"] = "T9";
        var s = Model().Read();
        Assert.Equal(["Old", "Plain", "Weekly"], Titles(s, done: false));
        Assert.Null(s.Tasks[0].Id); // not tickable until the app has it as open again
        Assert.Empty(Titles(s, done: true));
    }

    [Fact] public void Tasks_added_on_the_desktop_but_not_saved_yet_show_without_an_id() {
        _src.Registry["ToDoAdding"] = FakeSources.Records(["L1", "New one", new string('a', 32)]);
        var s = Model().Read();
        Assert.Equal("New one", s.Tasks[0].Title);
        Assert.Null(s.Tasks[0].Id);
    }

    [Fact] public void Tasks_deleted_on_the_desktop_stay_gone() {
        _src.Registry["ToDoDeleting"] = "T1\u001eT9";
        var s = Model().Read();
        Assert.Equal(["Weekly"], s.Tasks.Select(t => t.Title));
    }

    [Fact] public void A_huge_account_still_fits_one_line() {
        var title = new string('é', 5000);
        _src.Registry["ToDo"] = FakeSources.Records([.. Enumerable.Range(0, 900).Select(i => new[] { title, "L1", "", "0", $"LOCAL_ID_windows:{i:D32}", "0" })]);
        var s = Model().Read();
        Assert.True(System.Text.Encoding.UTF8.GetByteCount(Protocol.Serialize(s)) < 1048576);
    }
}

public class WidgetServiceTests
{
    readonly FakeTimeProvider _clock = new(DateTimeOffset.Parse("2026-12-01T12:00:00Z"));
    readonly FakeSources _src = new FakeSources { Cswap = """{"accounts":[{"email":"sam@x.y"}]}""" }.WithToDo();
    readonly FakeConn _phone = new("phone");
    bool _open = true;
    WidgetService Service() => new(_src, _ => _open, _clock);

    static Task Sub(WidgetService w, IConnection c, string widget, bool on = true) => w.OnCommandAsync(c, new WidgetSub(widget, on));
    static Task Tick(WidgetService w, IConnection c, string id, bool done = true) => w.OnCommandAsync(c, new TodoTick(id, done));

    [Fact] public async Task Nothing_is_read_while_no_phone_looks() {
        var w = Service();
        await w.TickAsync();
        Assert.Equal(0, _src.Reads + _src.CswapRuns + _src.Acts.Count);
        Assert.False(w.Watched);
    }

    [Fact] public async Task A_viewer_gets_the_page_and_then_only_changes() {
        var w = Service();
        await Sub(w, _phone, "batteries");
        await w.TickAsync();
        await w.TickAsync();
        Assert.IsType<Batteries>(Assert.Single(_phone.Sent));
        _src.Laptop = (79, false);
        await w.TickAsync();
        Assert.Equal(2, _phone.Sent.Count);
        Assert.Equal(0, _src.CswapRuns);
        Assert.Empty(_src.Acts);
    }

    [Fact] public async Task Leaving_the_page_or_disconnecting_stops_the_reading() {
        var w = Service();
        await Sub(w, _phone, "batteries");
        await Sub(w, _phone, "batteries", on: false);
        Assert.False(w.Watched);
        await Sub(w, _phone, "batteries");
        _open = false;
        await w.TickAsync();
        Assert.False(w.Watched);
        Assert.Empty(_phone.Sent);
    }

    [Fact] public async Task Looking_again_sends_the_page_again() {
        var w = Service();
        await Sub(w, _phone, "batteries");
        await w.TickAsync();
        await Sub(w, _phone, "batteries", on: false);
        await Sub(w, _phone, "batteries");
        await w.TickAsync();
        Assert.Equal(2, _phone.Sent.Count);
    }

    [Fact] public async Task A_phone_that_cannot_be_reached_is_forgotten() {
        var w = Service();
        await Sub(w, _phone, "batteries");
        _phone.FailSends = true;
        await w.TickAsync();
        Assert.False(w.Watched);
    }

    [Fact] public async Task Ai_limits_are_fetched_once_a_minute() {
        var w = Service();
        await Sub(w, _phone, "ai");
        await w.TickAsync();
        await w.TickAsync();
        Assert.Equal(1, _src.CswapRuns);
        Assert.IsType<AiLimits>(Assert.Single(_phone.Sent));
        _clock.Advance(TimeSpan.FromSeconds(61));
        await w.TickAsync();
        Assert.Equal(2, _src.CswapRuns);
    }

    [Fact] public async Task An_unknown_widget_is_ignored() {
        var w = Service();
        await Sub(w, _phone, "everything");
        Assert.False(w.Watched);
    }

    [Fact] public async Task Viewing_to_do_refreshes_completed_and_saves_queued_changes() {
        var w = Service();
        await Sub(w, _phone, "todo");
        await w.TickAsync();
        await w.TickAsync();
        Assert.Equal([["todo-completed"]], _src.Acts); // once per change of the data
        _src.Registry["ToDoPending"] = "T1";
        await w.TickAsync();
        await w.TickAsync();
        Assert.Equal([["todo-completed"], ["todo-flush"]], _src.Acts); // at most every 5 s
    }

    [Fact] public async Task Ticking_and_unticking_listed_tasks() {
        var w = Service();
        await Tick(w, _phone, "T1");
        await Tick(w, _phone, "T9", done: false);
        Assert.Equal([["todo-done", "T1"], ["todo-undone", "T9"]], _src.Acts);
        Assert.Empty(_phone.Sent);
    }

    [Fact] public async Task A_second_tap_does_nothing_more() {
        var w = Service();
        await Tick(w, _phone, "T1");
        await Tick(w, _phone, "T1");
        Assert.Single(_src.Acts);
        Assert.Empty(_phone.Sent);
    }

    [Theory] [InlineData("nope", true)] [InlineData("T1 & calc", true)] [InlineData("L1", true)] [InlineData("", false)]
    public async Task Only_ids_the_laptop_lists(string id, bool done) {
        await Tick(Service(), _phone, id, done);
        Assert.Empty(_src.Acts);
        Assert.IsType<Error>(Assert.Single(_phone.Sent));
    }

    [Fact] public async Task Repeating_tasks_are_not_ticked() {
        await Tick(Service(), _phone, "T2");
        Assert.Empty(_src.Acts);
        Assert.Contains("Repeating", Assert.IsType<Error>(Assert.Single(_phone.Sent)).Message);
    }

    [Fact] public async Task Without_Pulse_nothing_is_run() {
        _src.CanAct = false;
        await Tick(Service(), _phone, "T1");
        Assert.Empty(_src.Acts);
        Assert.IsType<Error>(Assert.Single(_phone.Sent));
    }

    [Theory] [InlineData(1, true)] [InlineData(-1, true)] [InlineData(2, false)] [InlineData(0, false)]
    public async Task A_failed_save_is_reported(int exit, bool error) {
        _src.ActExit = exit; // 2: queued until To Do closes
        await Tick(Service(), _phone, "T1");
        Assert.Equal(error, _phone.Sent.OfType<Error>().Any());
    }
}

public class CommandLineTests
{
    [Theory]
    [InlineData("plain", "plain")]
    [InlineData("two words", "\"two words\"")]
    [InlineData("", "\"\"")]
    [InlineData("say \"hi\"", "\"say \\\"hi\\\"\"")]
    [InlineData("C:\\dir\\", "C:\\dir\\")]
    [InlineData("C:\\a dir\\", "\"C:\\a dir\\\\\"")]
    [InlineData("a\\\"b", "\"a\\\\\\\"b\"")]
    public void Quotes_one_argument(string arg, string quoted) => Assert.Equal(quoted, CommandLine.Quote(arg));

    [Fact] public void Joins_exe_and_arguments() =>
        Assert.Equal("\"C:\\a b\\x.exe\" todo-done \"i d\"", CommandLine.Build("C:\\a b\\x.exe", ["todo-done", "i d"]));
}
