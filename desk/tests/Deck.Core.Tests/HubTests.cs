namespace Deck.Core.Tests;

public class HubTests
{
    const string HelloNoToken = """{"t":"hello","v":1,"device":"S25"}""";
    static string HelloWith(string token) => $$"""{"t":"hello","v":1,"device":"S25","token":"{{token}}"}""";
    static string PairWith(string code) => $$"""{"t":"pair","code":"{{code}}","device":"S25"}""";

    [Fact] public async Task Unpaired_hello_is_denied_and_opens_nothing() {
        var (hub, pairing, _, _, a) = Make.Hub();
        await hub.OnLineAsync(a, HelloNoToken);
        Assert.Equal("pair", Assert.IsType<Denied>(a.Sent.Single()).Reason);
        Assert.False(pairing.IsOpen);
    }

    [Fact] public async Task Pair_while_closed_is_denied() {
        var (hub, _, handler, _, a) = Make.Hub();
        await hub.OnLineAsync(a, PairWith("123456"));
        Assert.Equal("pair", Assert.IsType<Denied>(a.Sent.Single()).Reason);
        Assert.Empty(handler.Paired);
    }

    [Fact] public async Task Commands_before_pairing_are_ignored() {
        var (hub, _, handler, _, a) = Make.Hub();
        await hub.OnLineAsync(a, HelloNoToken);
        await hub.OnLineAsync(a, """{"t":"launch","id":"a1"}""");
        await hub.OnLineAsync(a, """{"t":"stats_sub","on":true}""");
        Assert.Empty(handler.Commands);
        Assert.Equal(0, hub.Subscribers);
    }

    [Fact] public async Task Right_code_pairs_and_the_token_works_next_time() {
        var (hub, pairing, handler, _, a) = Make.Hub();
        await hub.OnLineAsync(a, PairWith(pairing.Open()));
        var welcome = Assert.IsType<Welcome>(a.Sent.Single());
        Assert.Equal("LOQ", welcome.Laptop);
        Assert.False(pairing.IsOpen);

        var b = new FakeConn("b");
        await hub.OnLineAsync(b, HelloWith(welcome.Token));
        Assert.Equal(welcome.Token, Assert.IsType<Welcome>(b.Sent.Single()).Token);
        Assert.Equal([a, b], handler.Paired);

        await hub.OnLineAsync(b, """{"t":"launch","id":"a1"}""");
        Assert.IsType<Launch>(handler.Commands.Single().M);
    }

    [Fact] public async Task Unknown_token_is_denied() {
        var (hub, _, handler, _, a) = Make.Hub();
        await hub.OnLineAsync(a, HelloWith("not-a-real-token"));
        Assert.Equal("token", Assert.IsType<Denied>(a.Sent.Single()).Reason);
        Assert.Empty(handler.Paired);
    }

    [Fact] public async Task Five_wrong_codes_close_pairing() {
        var (hub, pairing, _, _, a) = Make.Hub();
        var code = pairing.Open();
        var wrong = code == "000000" ? "111111" : "000000";
        for (var i = 0; i < 5; i++) await hub.OnLineAsync(a, PairWith(wrong));
        await hub.OnLineAsync(a, PairWith(code));
        Assert.Equal(6, a.Sent.Count);
        Assert.All(a.Sent, m => Assert.IsType<Denied>(m));
        Assert.False(pairing.IsOpen);
    }

    [Fact] public async Task Wrong_version_is_denied() {
        var (hub, _, _, _, a) = Make.Hub();
        await hub.OnLineAsync(a, """{"t":"hello","v":2,"device":"S25"}""");
        Assert.Equal("version", Assert.IsType<Denied>(a.Sent.Single()).Reason);
    }

    [Fact] public async Task Two_paired_devices_both_get_broadcasts() {
        var (hub, pairing, _, _, phone) = Make.Hub();
        var tablet = new FakeConn("tablet");
        await hub.OnLineAsync(phone, PairWith(pairing.Open()));
        await hub.OnLineAsync(tablet, PairWith(pairing.Open()));
        var stranger = new FakeConn("stranger");
        await hub.OnLineAsync(stranger, HelloNoToken);

        await hub.BroadcastAsync(new Windows([]));
        Assert.IsType<Windows>(phone.Sent.Last());
        Assert.IsType<Windows>(tablet.Sent.Last());
        Assert.DoesNotContain(stranger.Sent, m => m is Windows);
    }

    [Fact] public async Task Hub_forgets_a_closed_client() {
        var (hub, pairing, _, _, a) = Make.Hub();
        await hub.OnLineAsync(a, PairWith(pairing.Open()));
        hub.OnClosed(a);
        await hub.BroadcastAsync(new Windows([]));
        Assert.DoesNotContain(a.Sent, m => m is Windows);
    }

    [Fact] public async Task Broadcast_drops_a_client_whose_send_fails() {
        var (hub, pairing, _, _, a) = Make.Hub();
        var b = new FakeConn("b");
        await hub.OnLineAsync(a, PairWith(pairing.Open()));
        await hub.OnLineAsync(b, PairWith(pairing.Open()));
        a.FailSends = true;
        await hub.BroadcastAsync(new Windows([]));
        Assert.True(a.Closed);
        Assert.IsType<Windows>(b.Sent.Last());
    }

    [Fact] public async Task Subscribers_counts_paired_devices_that_subscribed() {
        var (hub, pairing, handler, _, a) = Make.Hub();
        await hub.OnLineAsync(a, PairWith(pairing.Open()));
        await hub.OnLineAsync(a, """{"t":"stats_sub","on":true}""");
        Assert.Equal(1, hub.Subscribers);
        await hub.OnLineAsync(a, """{"t":"stats_sub","on":false}""");
        Assert.Equal(0, hub.Subscribers);
        await hub.OnLineAsync(a, """{"t":"stats_sub","on":true}""");
        hub.OnClosed(a);
        Assert.Equal(0, hub.Subscribers);
        Assert.Empty(handler.Commands);
    }

    [Fact] public async Task A_bad_line_is_ignored() {
        var (hub, pairing, handler, _, a) = Make.Hub();
        await hub.OnLineAsync(a, PairWith(pairing.Open()));
        await hub.OnLineAsync(a, "{not json");
        await hub.OnLineAsync(a, """{"t":"format_c"}""");
        Assert.Single(a.Sent);
        Assert.Empty(handler.Commands);
    }

    [Fact] public async Task Subscribing_to_stats_brings_the_last_minute() {
        var (hub, pairing, _, _, a) = Make.Hub();
        await hub.OnLineAsync(a, PairWith(pairing.Open()));
        for (var i = 0; i < 70; i++) hub.Remember(new Stats(i, null, null, null, 1, 2, 0, 0, null));
        await hub.OnLineAsync(a, """{"t":"stats_sub","on":true}""");
        var past = Assert.IsType<StatsHistory>(a.Sent.Last()).Items;
        Assert.Equal(60, past.Count);
        Assert.Equal(69, past[^1].Cpu);
    }

    [Fact] public async Task Disconnect_all_closes_and_forgets_every_phone() {
        var (hub, pairing, _, _, a) = Make.Hub();
        await hub.OnLineAsync(a, PairWith(pairing.Open()));
        Assert.Equal(1, hub.Phones);
        hub.DisconnectAll();
        Assert.Equal(0, hub.Phones);
        Assert.False(hub.IsOpen(a));
    }

    [Fact] public async Task A_paired_phone_gets_a_pong_for_each_ping() {
        var (hub, pairing, _, _, a) = Make.Hub();
        await hub.OnLineAsync(a, PairWith(pairing.Open()));
        Assert.False(hub.ExpectsPings(a));
        await hub.OnLineAsync(a, """{"t":"ping"}""");
        Assert.IsType<Pong>(a.Sent.Last());
        Assert.True(hub.ExpectsPings(a));
    }
}
