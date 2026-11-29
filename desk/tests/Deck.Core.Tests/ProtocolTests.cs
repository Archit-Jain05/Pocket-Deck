using System.Text.Json.Nodes;

namespace Deck.Core.Tests;

public class ProtocolTests
{
    public static TheoryData<string> FixtureLines()
    {
        var data = new TheoryData<string>();
        foreach (var f in Directory.GetFiles(Path.Combine(AppContext.BaseDirectory, "fixtures"), "*.json").Order())
            data.Add(File.ReadAllText(f).TrimEnd('\r', '\n'));
        return data;
    }

    [Theory] [MemberData(nameof(FixtureLines))]
    public void Every_fixture_round_trips(string line) =>
        Assert.Equal(JsonNode.Parse(line)!.ToJsonString(), JsonNode.Parse(Protocol.Serialize(Protocol.Parse(line)))!.ToJsonString());

    [Fact] public void There_are_fixtures() => Assert.True(FixtureLines().Count >= 20);

    [Fact] public void Type_may_come_after_other_fields() =>
        Assert.IsType<Launch>(Protocol.Parse("{\"id\":\"a1\",\"t\":\"launch\"}"));

    [Fact] public void Unknown_type_is_an_error() =>
        Assert.Throws<ProtocolException>(() => Protocol.Parse("{\"t\":\"format_c\"}"));

    [Fact] public void Bad_json_is_an_error() =>
        Assert.Throws<ProtocolException>(() => Protocol.Parse("{\"t\":"));
}
