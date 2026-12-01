using Microsoft.Extensions.Time.Testing;

namespace Deck.Core.Tests;

public class ClaudeProjectsTests
{
    [Fact] public void Pinned_first_then_recent_without_repeats() {
        var all = ClaudeProjects.Build([@"D:\Work\Api\"], [@"D:\Work\Site", @"d:\work\api", @"D:\Other"]);
        Assert.Equal([@"D:\Work\Api", @"D:\Work\Site", @"D:\Other"], all.Select(p => p.Path));
        Assert.Equal(["Api", "Site", "Other"], all.Select(p => p.Name));
        Assert.All(all, p => Assert.Matches("^[0-9a-f]{12}$", p.Id));
        Assert.Equal(all[0].Id, ClaudeProjects.Build([], [@"D:\Work\Api"])[0].Id); // same folder, same id
    }

    [Fact] public void Folders_with_the_same_name_show_their_parent() =>
        Assert.Equal([@"A\app", @"B\app", "D:\\"], ClaudeProjects.Build([], [@"D:\A\app", @"D:\B\app", @"D:\"]).Select(p => p.Name));

    [Fact] public void Only_ten_fit_the_page() =>
        Assert.Equal(10, ClaudeProjects.Build([], Enumerable.Range(1, 25).Select(i => $@"D:\p{i}")).Count);

    [Fact] public void The_folder_is_read_from_a_session_file() {
        Assert.Equal(@"D:\Work\Api", ClaudeProjects.CwdFrom(["not json", "{\"type\":\"summary\"}", "{\"cwd\":\"D:\\\\Work\\\\Api\",\"type\":\"user\"}"]));
        Assert.Null(ClaudeProjects.CwdFrom(["{\"cwd\":7}", ""]));
    }

    [Fact] public void Terminal_arguments_quote_the_folder_and_keep_wt_from_splitting_it() {
        Assert.Equal(@"-d ""D:\My Work"" ""C:\bin\claude.exe""", ClaudeProjects.TerminalArgs(@"D:\My Work", @"C:\bin\claude.exe", resume: false));
        Assert.Equal(@"-d ""D:\a\;b"" ""c.exe"" --continue", ClaudeProjects.TerminalArgs(@"D:\a;b", "c.exe", resume: true));
        Assert.Equal(@"-d ""D:\."" ""c.exe""", ClaudeProjects.TerminalArgs(@"D:\", "c.exe", resume: false)); // a trailing \ would eat the quote
    }
}

public class ClaudeServiceTests
{
    const string Accounts = """{"accounts":[{"number":1,"email":"sam@x.y","active":true},{"number":2,"email":"alex@x.y","active":false}]}""";

    static (WidgetService Service, FakeSources Source, FakeConn Phone) Make()
    {
        var source = new FakeSources { Cswap = Accounts };
        source.Recent.Add(@"D:\Work\Api");
        return (new WidgetService(source, _ => true, new FakeTimeProvider()), source, new FakeConn("a"));
    }

    [Fact] public async Task A_watching_phone_gets_names_but_no_paths() {
        var (service, _, phone) = Make();
        await service.OnCommandAsync(phone, new WidgetSub("claude", true));
        await service.TickAsync();
        var state = Assert.IsType<ClaudeState>(phone.Sent.Single());
        Assert.Equal("Api", state.Projects.Single().Name);
        Assert.DoesNotContain("Work", Protocol.Serialize(state));
    }

    [Fact] public async Task Start_opens_only_a_listed_project() {
        var (service, source, phone) = Make();
        await service.OnCommandAsync(phone, new ClaudeStart("000000000000"));
        Assert.IsType<Error>(phone.Sent.Single());
        Assert.Empty(source.Started);
        var id = ClaudeProjects.Build([], source.Recent)[0].Id;
        await service.OnCommandAsync(phone, new ClaudeStart(id, Resume: true));
        Assert.Equal([(@"D:\Work\Api", true)], source.Started);
    }

    [Fact] public async Task A_start_that_fails_says_why() {
        var (service, source, phone) = Make();
        source.StartProblem = "Windows Terminal isn't installed on the laptop.";
        await service.OnCommandAsync(phone, new ClaudeStart(ClaudeProjects.Build([], source.Recent)[0].Id));
        Assert.Equal(source.StartProblem, Assert.IsType<Error>(phone.Sent.Single()).Message);
    }

    [Fact] public async Task Switch_takes_only_a_listed_account_that_is_not_active() {
        var (service, source, phone) = Make();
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
        var (service, source, phone) = Make();
        source.SwitchWorks = false;
        await service.OnCommandAsync(phone, new WidgetSub("ai", true));
        await service.TickAsync();
        await service.OnCommandAsync(phone, new ClaudeSwitch(2));
        Assert.IsType<Error>(phone.Sent.Last());
    }

    [Fact] public void Accounts_carry_their_cswap_number() =>
        Assert.Equal([1, 2], AiLimitsParser.Parse(Accounts).Accounts.Select(a => a.Number));
}
