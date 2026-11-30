namespace Deck.Core.Tests;

public class WorkflowProtocolTests
{
    [Fact] public void A_workflow_parses_its_steps() {
        var w = Assert.IsType<Workflow>(Protocol.Parse("""{"t":"workflow","steps":[{"kind":"app","value":"a1","snap":"left"},{"kind":"keys","value":"win+d"}]}"""));
        Assert.Equal([new WorkflowStep("app", "a1", "left"), new WorkflowStep("keys", "win+d")], w.Steps);
    }

    [Theory]
    [InlineData("""{"t":"workflow"}""")]
    [InlineData("""{"t":"workflow","steps":null}""")]
    [InlineData("""{"t":"workflow","steps":[{"kind":"command"}]}""")]
    [InlineData("""{"t":"workflow","steps":[{"kind":"command","value":null}]}""")]
    public void A_workflow_missing_a_field_is_an_error(string line) =>
        Assert.Throws<ProtocolException>(() => Protocol.Parse(line));

    [Fact] public void The_phone_is_sent_ids_and_names_only() =>
        Assert.Equal("""{"t":"commands","items":[{"id":"a1","name":"Backup"}]}""",
            Protocol.Serialize(new Commands([new CommandItem("a1", "Backup")])));
}
