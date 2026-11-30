namespace Deck.Core.Tests;

/// Records what a workflow would do; nothing is really launched.
sealed class FakeDesk : IWorkflowDesk
{
    public List<string> Did { get; } = [];
    public List<WinItem> Open { get; } = [];
    /// The window an app opens when started, if any.
    public Dictionary<string, WinItem> Opens { get; } = [];
    public string? Broken;
    public TaskCompletionSource? Hold;

    public IReadOnlyList<WinItem> Windows() => [.. Open];
    public void Start(AppEntry app, bool maximised)
    {
        if (Broken == app.Name) throw new IOException("no");
        Did.Add($"start {app.Name}{(maximised ? " max" : "")}");
        if (Opens.TryGetValue(app.Name, out var w)) Open.Add(w);
    }
    public (string? Exe, string? AppId) Identity(AppEntry app) => (app.Name + ".exe", null);
    public string? AppIdOf(long hwnd) => null;
    public void Apply(long hwnd, string op, IReadOnlyList<WinItem> list) => Did.Add($"{op} {hwnd}");
    public void Press(IReadOnlyList<ushort> keys) => Did.Add($"keys {string.Join(",", keys)}");
    public void Media(string op) => Did.Add($"media {op}");
    public void Run(DeskCommand command)
    {
        if (Broken == command.Name) throw new IOException("no");
        Did.Add($"run {command.Path} {command.Args}");
    }
    public Task Delay(TimeSpan t) => Hold?.Task ?? Task.CompletedTask;
}

public class WorkflowRunnerTests
{
    static readonly AppEntry Code = new("a1", "Code", @"C:\menu\Code.lnk");
    static readonly AppEntry Chat = new("a2", "Chat", @"C:\menu\Chat.lnk");
    static readonly AppEntry Game = new("a3", "Game", @"C:\menu\Game.url");
    static readonly DeskCommand Server = new("Dev server", @"C:\tools\serve.cmd", "--port 80");
    static string ServerId => CommandList.Id(Server.Name);

    static WinItem Win(long hwnd, string exe) => new(hwnd, exe, exe, "k", false, false);

    readonly FakeDesk _desk = new();
    readonly FakeConn _phone = new("phone");
    IReadOnlyList<DeskCommand>? _commands = [Server];
    WorkflowRunner Runner() => new(_desk, () => [Code, Chat, Game], () => _commands);
    Task Run(params WorkflowStep[] steps) => Runner().RunAsync(_phone, steps);
    string[] Errors => [.. _phone.Sent.OfType<Error>().Select(e => e.Message)];

    [Fact] public async Task Steps_run_in_order() {
        _desk.Opens["Code"] = Win(7, "Code.exe");
        await Run(new("app", "a1", "left"), new("keys", "win+d"), new("media", "next"), new("command", ServerId));
        Assert.Equal(["start Code", "left 7", "keys 91,68", "media next", @"run C:\tools\serve.cmd --port 80"], _desk.Did);
        Assert.Empty(_phone.Sent);
    }

    [Fact] public async Task An_app_without_a_snap_opens_maximised_like_a_pinned_one() {
        _desk.Opens["Code"] = Win(7, "Code.exe");
        await Run(new WorkflowStep("app", "a1"));
        Assert.Equal(["start Code max", "maximise 7"], _desk.Did);
    }

    [Fact] public async Task A_game_is_left_to_manage_its_own_screen() {
        await Run(new WorkflowStep("app", "a3"));
        Assert.Equal(["start Game"], _desk.Did);
    }

    [Fact] public async Task An_app_already_open_is_snapped_where_it_is() {
        _desk.Open.AddRange([Win(1, "other.exe"), Win(2, "Chat.exe")]);
        await Run(new WorkflowStep("app", "a2", "right"));
        Assert.Equal(["start Chat", "right 2"], _desk.Did);
    }

    [Fact] public async Task A_window_that_never_shows_is_reported_and_the_rest_still_runs() {
        await Run(new("app", "a1", "left"), new("media", "stop"));
        Assert.Equal(["start Code", "media stop"], _desk.Did);
        Assert.Equal(["Couldn't find Code's window to snap it."], Errors);
    }

    [Theory]
    [InlineData("app", "nope", null)]
    [InlineData("app", @"C:\Windows\System32\cmd.exe", null)]
    [InlineData("app", "a1", "close")]
    [InlineData("app", "a1", "sideways")]
    [InlineData("keys", "calc", null)]
    [InlineData("media", "eject", null)]
    [InlineData("command", "Dev server", null)]
    [InlineData("command", @"C:\tools\serve.cmd", null)]
    [InlineData("command", "cmd /c del", null)]
    [InlineData("exec", "calc.exe", null)]
    public async Task One_step_that_isnt_allowed_stops_the_whole_workflow(string kind, string value, string? snap) {
        await Run(new("media", "next"), new(kind, value, snap));
        Assert.Empty(_desk.Did);
        Assert.Single(Errors);
    }

    [Fact] public async Task Empty_too_long_and_null_steps_are_refused() {
        await Run();
        await Run([.. Enumerable.Repeat(new WorkflowStep("media", "next"), WorkflowRunner.MaxSteps + 1)]);
        await Run(new WorkflowStep[] { null! });
        Assert.Empty(_desk.Did);
        Assert.Equal(3, Errors.Length);
    }

    [Fact] public async Task A_failed_step_stops_the_ones_after_it() {
        _desk.Broken = "Dev server";
        await Run(new("command", ServerId), new("media", "next"));
        Assert.Empty(_desk.Did);
        Assert.Equal(["Couldn't run Dev server."], Errors);
    }

    [Fact] public async Task One_workflow_runs_at_a_time() {
        var runner = Runner();
        _desk.Hold = new();
        var first = runner.RunAsync(_phone, [new("media", "next"), new("media", "prev")]);
        await runner.RunAsync(_phone, [new("media", "stop")]);
        Assert.Equal(["A workflow is already running."], Errors);
        _desk.Hold.SetResult();
        await first;
        await runner.RunAsync(_phone, [new("media", "stop")]);
        Assert.Equal(["media next", "media prev", "media stop"], _desk.Did);
    }

    [Fact] public async Task A_phone_that_dropped_doesnt_make_the_run_throw() {
        _phone.FailSends = true;
        await Run(new WorkflowStep("app", "nope"));
    }

    [Fact] public async Task The_command_list_has_ids_and_names_only() {
        await Runner().SendCommandsAsync(_phone);
        var sent = Assert.IsType<Commands>(_phone.Sent.Single());
        Assert.Equal([new CommandItem(ServerId, "Dev server")], sent.Items);
        Assert.DoesNotContain("serve.cmd", Protocol.Serialize(sent));
    }

    [Fact] public async Task A_broken_settings_file_is_said_and_gives_no_commands() {
        _commands = null;
        await Runner().SendCommandsAsync(_phone);
        Assert.Empty(Assert.Single(_phone.Sent.OfType<Commands>()).Items);
        Assert.Single(Errors);
    }
}

public class CommandListTests
{
    [Fact] public void Reads_the_commands_from_settings_json() {
        var read = CommandList.Read("""{"AdbPath":"","commands":[{"name":"A","path":"C:\\a.exe","args":"-x"},{"Name":"B","Path":"b.exe"}]}""");
        Assert.Equal([new DeskCommand("A", @"C:\a.exe", "-x"), new DeskCommand("B", "b.exe")], read);
    }

    [Fact] public void Unusable_entries_are_left_out() {
        var read = CommandList.Read("""{"Commands":[null,{"Name":"","Path":"a.exe"},{"Name":"B"},{"Name":"C","Path":null},{"Name":"D","Path":"d.exe","Args":null},{"Name":"d","Path":"other.exe"}]}""");
        Assert.Equal([new DeskCommand("D", "d.exe")], read);
    }

    [Theory] [InlineData("{}")] [InlineData("""{"Commands":null}""")]
    public void No_commands_is_an_empty_list(string json) => Assert.Empty(CommandList.Read(json)!);

    [Theory] [InlineData("""{"Commands":[{"Name":"A","Path":"C:\tools\x"}""")] [InlineData("""{"Commands":"calc"}""")]
    public void A_broken_file_is_null(string json) => Assert.Null(CommandList.Read(json));

    [Fact] public void Ids_come_from_the_name_and_ignore_case() {
        Assert.Equal(CommandList.Id("Backup"), CommandList.Id("BACKUP"));
        Assert.NotEqual(CommandList.Id("Backup"), CommandList.Id("Backup 2"));
        Assert.Equal(12, CommandList.Id("Backup").Length);
    }
}
