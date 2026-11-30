namespace Deck.Core.Tests;

public class AdapterRulesTests
{
    [Theory]
    [InlineData("WiFi", true)]
    [InlineData("Ethernet 2", true)]
    [InlineData("vEthernet (Default Switch)", true)]
    [InlineData("Local Area Connection* 10", true)]
    [InlineData("WiFi-WFP Native MAC Layer LightWeight Filter-0000", false)]
    [InlineData("Ethernet-Npcap Packet Driver (NPCAP)-0000", false)]
    public void Filter_drivers_stacked_on_an_adapter_are_not_adapters(string name, bool real) =>
        Assert.Equal(real, AdapterRules.IsAdapter(name));
}
