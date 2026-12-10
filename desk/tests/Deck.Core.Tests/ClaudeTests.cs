using Microsoft.Extensions.Time.Testing;

namespace Deck.Core.Tests;

public class ClaudeSessionsTests
{
    [Fact] public void The_folder_is_read_from_a_session_file() {
        Assert.Equal(@"D:\Work\Api", ClaudeSessions.CwdFrom(["not json", "{\"type\":\"summary\"}", "{\"cwd\":\"D:\\\\Work\\\\Api\",\"type\":\"user\"}"]));
        Assert.Null(ClaudeSessions.CwdFrom(["{\"cwd\":7}", ""]));
    }

    static string In(string cwd) => "{\"type\":\"user\",\"cwd\":\"" + cwd.Replace("\\", "\\\\") + "\"}";

    [Fact] public void A_chat_reopens_from_the_folder_it_is_kept_under() {
        // `claude --resume` only looks in the current folder's project.
        Assert.Equal(@"D:\My Work", ClaudeSessions.FolderFor([In(@"D:\Other"), In(@"D:\My Work")], "D--My-Work"));
        Assert.Equal(@"D:\", ClaudeSessions.FolderFor([In(@"D:\")], "d--"));
        // A carried-on chat can open with pages of other lines before the first folder.
        Assert.Equal(@"D:\a", ClaudeSessions.FolderFor([.. Enumerable.Repeat("{\"type\":\"mode\"}", 200), In(@"D:\a")], "D--a"));
        Assert.Equal(@"D:\moved", ClaudeSessions.FolderFor([In(@"D:\moved")], "D--gone")); // nothing matches: the first one
        Assert.Null(ClaudeSessions.FolderFor(["{\"cwd\":7}"], "D--a"));
    }

    [Fact] public void A_session_is_called_what_you_named_it_else_what_claude_did() {
        string[] ai = ["{\"type\":\"agent-name\",\"agentName\":\"agent\"}", "{\"type\":\"ai-title\",\"aiTitle\":\"Old\"}", "{\"type\":\"ai-title\",\"aiTitle\":\"Fix the build\"}"];
        Assert.Equal("Fix the build", ClaudeSessions.NameFrom(ai)); // the latest
        Assert.Equal("deck", ClaudeSessions.NameFrom([.. ai, "{\"type\":\"custom-title\",\"customTitle\":\"deck\"}", "{\"type\":\"ai-title\",\"aiTitle\":\"Later\"}"]));
        Assert.Equal("agent", ClaudeSessions.NameFrom([ai[0]]));
    }

    [Fact] public void Names_are_one_short_line_and_chat_text_is_never_one() {
        Assert.Equal("a b", ClaudeSessions.NameFrom(["{\"type\":\"custom-title\",\"customTitle\":\" a\\nb \"}"]));
        Assert.Equal(80, ClaudeSessions.NameFrom(["{\"type\":\"custom-title\",\"customTitle\":\"" + new string('x', 200) + "\"}"])!.Length);
        Assert.Null(ClaudeSessions.NameFrom(["{\"type\":\"user\",\"message\":\"custom-title\"}", "cut off \"ai-title\"", "{\"type\":\"custom-title\",\"customTitle\":\"  \"}"]));
    }

    static string Moved(string to) => "{\"type\":\"continued-in\",\"sessionId\":\"a\",\"continuedInSessionId\":\"" + to + "\"}";
    const string Said = "{\"type\":\"user\",\"message\":{}}";

    [Fact] public void A_chat_carried_on_elsewhere_says_where() {
        Assert.Equal("b", ClaudeSessions.ContinuedIn([Said, Moved("b"), "{\"type\":\"mode\",\"mode\":\"user\"}"]));
        Assert.Null(ClaudeSessions.ContinuedIn([Moved("b"), Said])); // picked up again here since
        Assert.Null(ClaudeSessions.ContinuedIn([Said]));
    }

    static readonly IReadOnlyList<string> None = [];

    [Fact] public void Only_where_a_chat_carried_on_is_listed() {
        ClaudeSession s(string id) => new(id, "Gold", "D:/g");
        var list = ClaudeSessions.Current([(s("new"), null, None), (s("old"), "new", None), (s("orphan"), "gone", None)]);
        Assert.Equal(["new", "orphan"], list.Select(c => c.Id)); // its continuation is missing: keep it
    }

    [Fact] public void A_chat_started_from_another_of_the_same_name_replaces_it() {
        ClaudeSession s(string id, string name = "Scripts", string folder = "D:/p") => new(id, name, folder);
        var list = ClaudeSessions.Current([
            (s("new"), null, ["old"]), (s("old"), null, None), // same chat carried on, never marked
            (s("topic"), null, ["parent"]), (s("parent", "Another name"), null, None), // a new topic from it: both stay
            (s("other"), null, ["elsewhere"]), (s("elsewhere", folder: "D:/q"), null, None)]);
        Assert.Equal(["new", "topic", "parent", "other", "elsewhere"], list.Select(c => c.Id));
    }

    [Fact] public void Where_a_chat_was_started_from_is_read_from_its_lines() {
        const string Line = "{\"type\":\"derived-from\",\"v\":1,\"sessions\":[{\"type\":\"claude_code_session\",\"id\":\"a\",\"via\":\"clear\"},{\"type\":\"claude_code_session\",\"id\":\"b\",\"via\":\"resume\"}]}";
        Assert.Equal(["a", "b"], ClaudeSessions.DerivedFrom([Line, "{\"type\":\"mode\"}", "not json"]));
    }

    const string Id = "0f8fad5b-d9cb-469f-a165-70867728950e";

    static (string Before, string Command) Split(string args) {
        var parts = args.Split(" -EncodedCommand ");
        return (parts[0], System.Text.Encoding.Unicode.GetString(Convert.FromBase64String(parts[1])));
    }

    [Fact] public void Claude_runs_in_PowerShell_which_stays_open() {
        var (before, command) = Split(ClaudeSessions.TerminalArgs(@"D:\My Work", @"C:\PS 7\pwsh.exe", @"C:\bin\claude.exe", resume: null));
        Assert.Equal(@"-d ""D:\My Work"" ""C:\PS 7\pwsh.exe"" -NoLogo -NoExit", before);
        Assert.Equal(@"& 'C:\bin\claude.exe'", command);
        Assert.Equal($@"& 'C:\bin\claude.exe' --resume {Id}", Split(ClaudeSessions.TerminalArgs(@"D:\a", "pwsh.exe", @"C:\bin\claude.exe", Id)).Command);
    }

    [Fact] public void Odd_paths_cannot_break_out() {
        var (before, command) = Split(ClaudeSessions.TerminalArgs(@"D:\a;b", "pwsh.exe", @"C:\it's; here\claude.exe", null));
        Assert.StartsWith(@"-d ""D:\a\;b""", before); // wt splits at an unescaped ';'
        Assert.Equal(@"& 'C:\it''s; here\claude.exe'", command);
        Assert.StartsWith(@"-d ""D:\.""", ClaudeSessions.TerminalArgs(@"D:\", "pwsh.exe", "c.exe", null)); // a trailing \ would eat the quote
    }

    [Fact] public void Only_a_session_id_goes_on_the_command_line() =>
        Assert.Throws<ArgumentException>(() => ClaudeSessions.TerminalArgs(@"D:\a", "pwsh.exe", "c.exe", "x; calc"));
}

public class ClaudeServiceTests
{
    const string Accounts = """{"accounts":[{"number":1,"email":"sam@x.y","active":true},{"number":2,"email":"alex@x.y","active":false}]}""";
    static ClaudeSession Session(int n) => new($"id{n}", $"Chat {n}", $@"D:\Work\p{n}");

    static (WidgetService Service, FakeSources Source, FakeConn Phone, FakeTimeProvider Clock) Make()
    {
        var source = new FakeSources { Cswap = Accounts };
        source.Sessions.Add(Session(1));
        var clock = new FakeTimeProvider();
        return (new WidgetService(source, _ => true, clock), source, new FakeConn("a"), clock);
    }

    static IEnumerable<string> Names(Msg m) => Assert.IsType<ClaudeState>(m).Sessions.Select(s => s.Name);

    [Fact] public async Task A_watching_phone_gets_every_session_by_name_but_no_paths() {
        var (service, source, phone, _) = Make();
        source.Sessions.AddRange(Enumerable.Range(2, 29).Select(Session));
        await service.OnCommandAsync(phone, new WidgetSub("claude", true));
        await service.TickAsync();
        Assert.Equal(30, Names(phone.Sent.Single()).Count());
        Assert.DoesNotContain("Work", Protocol.Serialize(phone.Sent.Single()));
    }

    [Fact] public async Task Tiles_keep_their_places_while_the_page_is_open() {
        var (service, source, phone, clock) = Make();
        source.Sessions.Add(Session(2));
        await service.OnCommandAsync(phone, new WidgetSub("claude", true));
        await service.TickAsync();
        // 2 was just written to, and 3 is new: only the new one moves in, at the front.
        source.Sessions.Clear();
        source.Sessions.AddRange([Session(2), Session(3), Session(1)]);
        clock.Advance(TimeSpan.FromSeconds(31));
        await service.TickAsync();
        Assert.Equal(["Chat 3", "Chat 1", "Chat 2"], Names(phone.Sent.Last()));
        // Opening the page again sorts by recent use.
        await service.OnCommandAsync(phone, new WidgetSub("claude", true));
        await service.TickAsync();
        Assert.Equal(["Chat 2", "Chat 3", "Chat 1"], Names(phone.Sent.Last()));
    }

    [Fact] public async Task Start_opens_only_a_listed_session() {
        var (service, source, phone, _) = Make();
        await service.OnCommandAsync(phone, new ClaudeStart("nope", Resume: true));
        Assert.IsType<Error>(phone.Sent.Single());
        Assert.Empty(source.Started);
        await service.OnCommandAsync(phone, new ClaudeStart("id1", Resume: true));
        await service.OnCommandAsync(phone, new ClaudeStart("id1")); // a new chat in its folder
        Assert.Equal([(@"D:\Work\p1", "id1"), (@"D:\Work\p1", null)], source.Started);
    }

    [Fact] public async Task A_new_session_starts_in_the_folder_last_worked_in() {
        var (service, source, phone, _) = Make();
        await service.OnCommandAsync(phone, new ClaudeStart(""));
        Assert.Equal([(@"D:\Work\p1", (string?)null)], source.Started);
    }

    [Fact] public async Task Delete_removes_only_a_listed_session_and_watchers_see_it_go() {
        var (service, source, phone, _) = Make();
        source.Sessions.Add(Session(2));
        await service.OnCommandAsync(phone, new WidgetSub("claude", true));
        await service.TickAsync();
        await service.OnCommandAsync(phone, new ClaudeDelete("nope"));
        Assert.IsType<Error>(phone.Sent.Last());
        Assert.Equal(2, source.Sessions.Count);
        await service.OnCommandAsync(phone, new ClaudeDelete("id2"));
        await service.TickAsync();
        Assert.Equal(["id1"], source.Sessions.Select(s => s.Id));
        Assert.Equal(["Chat 1"], Names(phone.Sent.Last()));
    }

    [Fact] public async Task A_delete_that_fails_says_why() {
        var (service, source, phone, _) = Make();
        source.DeleteProblem = "The laptop couldn't delete that conversation.";
        await service.OnCommandAsync(phone, new ClaudeDelete("id1"));
        Assert.Equal(source.DeleteProblem, Assert.IsType<Error>(phone.Sent.Single()).Message);
        Assert.Single(source.Sessions);
    }

    [Fact] public async Task A_start_that_fails_says_why() {
        var (service, source, phone, _) = Make();
        source.StartProblem = "Windows Terminal isn't installed on the laptop.";
        await service.OnCommandAsync(phone, new ClaudeStart("id1"));
        Assert.Equal(source.StartProblem, Assert.IsType<Error>(phone.Sent.Single()).Message);
    }

    [Fact] public async Task Switch_takes_only_a_listed_account_that_is_not_active() {
        var (service, source, phone, _) = Make();
        await service.OnCommandAsync(phone, new WidgetSub("ai", true));
        await service.TickAsync();
        await service.OnCommandAsync(phone, new ClaudeSwitch(9));
        Assert.IsType<Error>(phone.Sent.Last());
        await service.OnCommandAsync(phone, new ClaudeSwitch(1)); // already active
        Assert.Empty(source.Switched);
        await service.OnCommandAsync(phone, new ClaudeSwitch(2));
        Assert.Equal([2], source.Switched);
        var runs = source.CswapRuns;
        await service.TickAsync();
        Assert.Equal(runs + 1, source.CswapRuns); // read again at once, not a minute later
    }

    [Fact] public async Task A_switch_that_fails_says_so() {
        var (service, source, phone, _) = Make();
        source.SwitchWorks = false;
        await service.OnCommandAsync(phone, new WidgetSub("ai", true));
        await service.TickAsync();
        await service.OnCommandAsync(phone, new ClaudeSwitch(2));
        Assert.IsType<Error>(phone.Sent.Last());
    }

    [Fact] public void Accounts_carry_their_cswap_number() =>
        Assert.Equal([1, 2], AiLimitsParser.Parse(Accounts).Accounts.Select(a => a.Number));
}
