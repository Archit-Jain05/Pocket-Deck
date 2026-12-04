namespace Deck.Core.Tests;

sealed class FakeBuds : IBuds
{
    public int Reads;
    public BudsState State = new("Buds2", true, 80, 75, null, "ear", "case");

    public List<(string Op, int Value)> Sets { get; } = [];
    public bool FailSets;
    public int Releases;

    public void Release() => Releases++;

    public Task SetAsync(string op, int value)
    {
        if (FailSets) throw new IOException();
        Sets.Add((op, value));
        return Task.CompletedTask;
    }

    public Task<BudsState> ReadAsync()
    {
        Reads++;
        return Task.FromResult(State);
    }
}

public class BudsTests
{
    // As a Galaxy Buds2 sent it, the moment the link opened.
    const string Status = "FD2A08610B036464010112010100BF3301003A013A010000036601010010000001002200010100004000009DEEDD";
    const string Other = "FD0654C2260101BA49DD";

    static byte[] Hex(string h) => Convert.FromHexString(h);

    [Fact] public void The_status_gives_each_buds_battery_and_where_it_is() {
        var r = GalaxyBuds.Parse(Hex(Status))!;
        Assert.Equal((100, 100), (r.Left, r.Right));
        Assert.Equal(("out", "ear"), (r.LeftPlace, r.RightPlace));
        Assert.Null(r.Case); // the case isn't saying
        Assert.Equal(0, r.Equaliser); // normal
    }

    [Fact] public void Other_messages_are_not_a_status() => Assert.Null(GalaxyBuds.Parse(Hex(Other)));

    [Fact] public void A_battery_that_isnt_a_percentage_is_left_out() {
        var frame = Hex(Status);
        frame[6] = 0xFF; // the left bud's byte
        Assert.Null(GalaxyBuds.Parse(frame)!.Left);
    }

    [Fact] public void Frames_are_cut_from_a_stream_that_arrives_in_pieces() {
        var all = Hex(Other + Status);
        var buffer = new List<byte>(all.Take(20)); // one whole frame and part of the next
        var first = GalaxyBuds.Frames(buffer);
        Assert.Single(first);
        buffer.AddRange(all.Skip(20));
        var second = GalaxyBuds.Frames(buffer);
        Assert.Equal(Hex(Status), Assert.Single(second));
        Assert.Empty(buffer);
    }

    [Fact] public void Noise_before_a_frame_is_skipped() {
        var buffer = new List<byte>([0x01, 0x02, .. Hex(Other)]);
        Assert.Equal(Hex(Other), Assert.Single(GalaxyBuds.Frames(buffer)));
    }

    readonly FakeBuds _buds = new();
    readonly FakeConn _phone = new("phone");

    [Fact] public async Task Nothing_is_read_until_a_phone_looks() {
        await new BudsScreen(_buds).TickAsync();
        Assert.Equal(0, _buds.Reads);
    }

    [Fact] public async Task A_phone_looking_gets_the_state_at_once_and_on_every_tick_until_it_stops() {
        var screen = new BudsScreen(_buds);
        await screen.OnAsync(_phone, new BudsSub(true));
        await screen.TickAsync();
        Assert.Equal([_buds.State, _buds.State], _phone.Sent);
        await screen.OnAsync(_phone, new BudsSub(false));
        await screen.TickAsync();
        Assert.Equal(2, _phone.Sent.Count);
        Assert.Equal(1, _buds.Releases); // the last one left: the buds are let go
    }

    [Fact] public void The_messages_go_over_the_wire_by_name() {
        Assert.Contains("\"t\":\"buds_state\"", Protocol.Serialize(_buds.State));
        Assert.IsType<BudsSub>(Protocol.Parse("{\"t\":\"buds_sub\",\"on\":true}"));
    }

    [Fact] public void A_noise_command_is_framed_as_the_buds_app_does() {
        // Sent to a Galaxy Buds2, which answered both.
        Assert.Equal(Hex("FD04007801D191DD"), GalaxyBuds.NoiseControl(1));
        Assert.Equal(Hex("FD04007802B2A1DD"), GalaxyBuds.NoiseControl(2));
        Assert.Equal(Hex("FD04007800F081DD"), GalaxyBuds.NoiseControl(0));
    }

    [Fact] public async Task A_phone_can_set_the_noise_mode_and_gets_the_state_after() {
        var screen = new BudsScreen(_buds);
        await screen.OnAsync(_phone, new BudsSub(true));
        _phone.Sent.Clear();
        await screen.OnAsync(_phone, new BudsCmd("noise", 2));
        Assert.Equal([("noise", 2)], _buds.Sets);
        Assert.Equal([_buds.State], _phone.Sent);
    }

    [Fact] public async Task Anything_else_is_refused_and_a_failure_is_told() {
        var screen = new BudsScreen(_buds);
        await screen.OnAsync(_phone, new BudsCmd("noise", 3));
        await screen.OnAsync(_phone, new BudsCmd("volume", 1));
        await screen.OnAsync(_phone, new BudsCmd("equaliser", 6));
        Assert.Empty(_buds.Sets);
        Assert.Equal(3, _phone.Sent.OfType<Error>().Count());
        _buds.FailSets = true;
        await screen.OnAsync(_phone, new BudsCmd("noise", 1));
        Assert.Equal(4, _phone.Sent.OfType<Error>().Count());
    }

    [Fact] public async Task A_phone_can_pick_an_equaliser_preset() {
        var screen = new BudsScreen(_buds);
        await screen.OnAsync(_phone, new BudsCmd("equaliser", 4));
        Assert.Equal([("equaliser", 4)], _buds.Sets);
        Assert.Equal(GalaxyBuds.Frame(0x86, 4), GalaxyBuds.Command("equaliser", 4));
        Assert.Equal(GalaxyBuds.NoiseControl(2), GalaxyBuds.Command("noise", 2));
        Assert.Equal(GalaxyBuds.Frame(0x90, 0), GalaxyBuds.Command("touch", 1)); // on: the touchpad not locked
        Assert.Equal(GalaxyBuds.Frame(0x90, 1), GalaxyBuds.Command("touch", 0));
        Assert.True(BudsScreen.Allowed("touch", 1));
        Assert.False(BudsScreen.Allowed("touch", 2));
    }
}
