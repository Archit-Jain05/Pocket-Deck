using Microsoft.Extensions.Time.Testing;

namespace Deck.Core.Tests;

public class GitHubTests
{
    // 2026-11-29 is a Sunday; the last week stops at Tuesday.
    const string Reply = """
    {"data":{"viewer":{"login":"sam","followers":{"totalCount":3},
      "contributionsCollection":{"contributionCalendar":{"totalContributions":12,"weeks":[
        {"contributionDays":[{"date":"2026-11-22","weekday":0,"contributionLevel":"NONE"},{"date":"2026-11-23","weekday":1,"contributionLevel":"FIRST_QUARTILE"},
          {"date":"2026-11-24","weekday":2,"contributionLevel":"SECOND_QUARTILE"},{"date":"2026-11-25","weekday":3,"contributionLevel":"THIRD_QUARTILE"},
          {"date":"2026-11-26","weekday":4,"contributionLevel":"FOURTH_QUARTILE"},{"date":"2026-11-27","weekday":5,"contributionLevel":"NONE"},{"date":"2026-11-28","weekday":6,"contributionLevel":"NONE"}]},
        {"contributionDays":[{"date":"2026-11-29","weekday":0,"contributionLevel":"NONE"},{"date":"2026-11-30","weekday":1,"contributionLevel":"FOURTH_QUARTILE"},{"date":"2026-12-01","weekday":2,"contributionLevel":"FIRST_QUARTILE"}]}]}},
      "repositories":{"totalCount":2,"nodes":[
        {"name":"deck","url":"https://github.com/sam/deck","isPrivate":false,"stargazerCount":5,"pushedAt":"2026-12-01T10:00:00Z","primaryLanguage":{"name":"Dart","color":"#00B4AB"}},
        {"name":"secret","url":"https://github.com/sam/secret","isPrivate":true,"stargazerCount":0,"pushedAt":null,"primaryLanguage":null},
        {"name":"evil","url":"file:///C:/Windows/System32/calc.exe","isPrivate":false,"stargazerCount":0,"pushedAt":null,"primaryLanguage":null}]}}}}
    """;

    [Fact] public void Reads_the_calendar_and_the_repositories() {
        var (state, urls) = GitHubParser.Parse(Reply);
        Assert.True(state.Available);
        Assert.Equal(("sam", 12, 3, 2), (state.Login, state.Total, state.Followers, state.RepoCount));
        Assert.Equal("2026-11-22", state.From);
        Assert.Equal(["0123400", "041...."], state.Weeks); // a level per weekday; '.' for days not there
        var deck = state.Repos[0];
        Assert.Equal(("deck", false, 5, "Dart", "#00B4AB"), (deck.Name, deck.Private, deck.Stars, deck.Language, deck.Color));
        Assert.Equal(1796119200L, deck.PushedAt);
        Assert.True(state.Repos[1].Private);
        Assert.Equal("https://github.com/sam/deck", urls[deck.Id]);
    }

    [Fact] public void Only_github_pages_can_be_opened_and_no_address_leaves_the_laptop() {
        var (state, urls) = GitHubParser.Parse(Reply);
        Assert.Equal(["deck", "secret"], state.Repos.Select(r => r.Name));
        Assert.All(urls.Values, u => Assert.StartsWith("https://github.com/", u));
        Assert.DoesNotContain("https://", Protocol.Serialize(state));
    }

    [Theory] [InlineData(null)] [InlineData("")] [InlineData("gh: not logged in")] [InlineData("{\"errors\":[]}")] [InlineData("{\"data\":{\"viewer\":null}}")]
    public void Anything_else_is_unavailable(string? reply) => Assert.False(GitHubParser.Parse(reply).State.Available);

    static (WidgetService Service, FakeSources Source, FakeConn Phone, FakeTimeProvider Clock) Make()
    {
        var source = new FakeSources { GitHub = Reply };
        var clock = new FakeTimeProvider();
        return (new WidgetService(source, _ => true, clock), source, new FakeConn("a"), clock);
    }

    [Fact] public async Task A_watching_phone_gets_it_and_it_is_read_again_only_after_ten_minutes() {
        var (service, source, phone, clock) = Make();
        await service.TickAsync();
        Assert.Equal(0, source.GitHubRuns); // nobody looking
        await service.OnCommandAsync(phone, new WidgetSub("github", true));
        await service.TickAsync();
        await service.TickAsync();
        Assert.Equal("sam", Assert.IsType<GitHubState>(phone.Sent.Single()).Login);
        clock.Advance(TimeSpan.FromMinutes(9));
        await service.TickAsync();
        Assert.Equal(1, source.GitHubRuns);
        clock.Advance(TimeSpan.FromMinutes(2));
        await service.TickAsync();
        Assert.Equal(2, source.GitHubRuns);
    }

    [Fact] public async Task A_failure_is_tried_again_sooner() {
        var (service, source, phone, clock) = Make();
        source.GitHub = null;
        await service.OnCommandAsync(phone, new WidgetSub("github", true));
        await service.TickAsync();
        await service.TickAsync();
        Assert.False(Assert.IsType<GitHubState>(phone.Sent.Single()).Available);
        clock.Advance(TimeSpan.FromSeconds(61));
        await service.TickAsync();
        Assert.Equal(2, source.GitHubRuns);
    }

    [Fact] public async Task Opens_only_a_repository_on_the_list() {
        var (service, source, phone, _) = Make();
        await service.OnCommandAsync(phone, new WidgetSub("github", true));
        await service.TickAsync();
        await service.OnCommandAsync(phone, new RepoOpen("nope"));
        Assert.IsType<Error>(phone.Sent.Last());
        Assert.Empty(source.Opened);
        await service.OnCommandAsync(phone, new RepoOpen(GitHubParser.Parse(Reply).State.Repos[0].Id));
        Assert.Equal(["https://github.com/sam/deck"], source.Opened);
    }
}
