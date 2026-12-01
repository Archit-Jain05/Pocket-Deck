using System.Text.Json;

namespace Deck.Core;

/// Open a listed repository's page in the laptop's browser.
public sealed record RepoOpen(string Id) : WidgetMsg;

/// The signed-in user's year of contributions and their repositories. Weeks
/// are seven characters, Sunday first: the day's level 0..4, or '.' for none.
public sealed record GitHubState(bool Available, string Login, int Total, int Followers, int RepoCount, string From,
    IReadOnlyList<string> Weeks, IReadOnlyList<GitHubRepo> Repos) : Msg;

/// PushedAt is Unix seconds. The address stays on the laptop.
public sealed record GitHubRepo(string Id, string Name, bool Private, int Stars, string? Language, string? Color, long? PushedAt);

/// Reads the reply to Query, as the GitHub CLI prints it.
public static class GitHubParser
{
    public const string Query = "query { viewer { login followers { totalCount } "
        + "contributionsCollection { contributionCalendar { totalContributions weeks { contributionDays { date weekday contributionLevel } } } } "
        + "repositories(first: 100, ownerAffiliations: OWNER, orderBy: {field: PUSHED_AT, direction: DESC}) "
        + "{ totalCount nodes { name url isPrivate stargazerCount pushedAt primaryLanguage { name color } } } } }";

    public static readonly GitHubState Nothing = new(false, "", 0, 0, 0, "", [], []);

    public static (GitHubState State, IReadOnlyDictionary<string, string> Urls) Parse(string? json)
    {
        var urls = new Dictionary<string, string>();
        if (string.IsNullOrWhiteSpace(json)) return (Nothing, urls);
        try
        {
            using var doc = JsonDocument.Parse(json);
            var me = doc.RootElement.GetProperty("data").GetProperty("viewer");
            var calendar = me.GetProperty("contributionsCollection").GetProperty("contributionCalendar");
            var weeks = new List<string>();
            var from = "";
            foreach (var week in calendar.GetProperty("weeks").EnumerateArray())
            {
                var days = ".......".ToCharArray();
                foreach (var day in week.GetProperty("contributionDays").EnumerateArray())
                {
                    if (from.Length == 0) from = day.GetProperty("date").GetString() ?? "";
                    var weekday = day.GetProperty("weekday").GetInt32();
                    if (weekday is >= 0 and < 7) days[weekday] = Level(day.GetProperty("contributionLevel").GetString());
                }
                weeks.Add(new string(days));
            }
            var repositories = me.GetProperty("repositories");
            var repos = new List<GitHubRepo>();
            foreach (var r in repositories.GetProperty("nodes").EnumerateArray())
            {
                var url = r.GetProperty("url").GetString() ?? "";
                if (!url.StartsWith("https://github.com/", StringComparison.Ordinal)) continue; // nothing else is ever opened
                var id = AppCatalog.Hash("repo:" + url);
                urls[id] = url;
                var language = r.GetProperty("primaryLanguage") is { ValueKind: JsonValueKind.Object } l ? l : (JsonElement?)null;
                repos.Add(new GitHubRepo(id, r.GetProperty("name").GetString() ?? "", r.GetProperty("isPrivate").GetBoolean(),
                    r.GetProperty("stargazerCount").GetInt32(),
                    language?.GetProperty("name").GetString(), language?.GetProperty("color").GetString(),
                    r.GetProperty("pushedAt") is { ValueKind: JsonValueKind.String } p && p.TryGetDateTimeOffset(out var at) ? at.ToUnixTimeSeconds() : null));
            }
            return (new GitHubState(true, me.GetProperty("login").GetString() ?? "", calendar.GetProperty("totalContributions").GetInt32(),
                me.GetProperty("followers").GetProperty("totalCount").GetInt32(), repositories.GetProperty("totalCount").GetInt32(),
                from, weeks, repos), urls);
        }
        catch (Exception e) when (e is JsonException or KeyNotFoundException or InvalidOperationException or FormatException)
        {
            return (Nothing, new Dictionary<string, string>());
        }
    }

    static char Level(string? level) => level switch
    {
        "FIRST_QUARTILE" => '1',
        "SECOND_QUARTILE" => '2',
        "THIRD_QUARTILE" => '3',
        "FOURTH_QUARTILE" => '4',
        _ => '0',
    };
}
