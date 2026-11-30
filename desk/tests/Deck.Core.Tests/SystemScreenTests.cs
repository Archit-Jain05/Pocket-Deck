namespace Deck.Core.Tests;

sealed class FakeControls : ISystemControls
{
    public int Reads;
    public bool FailReads, FailSets;
    public List<(string Op, int Value)> Sets { get; } = [];
    public SystemState State = new(true, "Home", true, 60, false, 1, false);

    public Task<SystemState> ReadAsync()
    {
        Reads++;
        return FailReads ? throw new InvalidOperationException() : Task.FromResult(State);
    }

    public Task SetAsync(string op, int value)
    {
        if (FailSets) throw new InvalidOperationException();
        Sets.Add((op, value));
        return Task.CompletedTask;
    }
}

public class SystemScreenTests
{
    readonly FakeControls _controls = new();
    readonly FakeConn _phone = new("phone");
    SystemScreen Screen() => new(_controls);

    [Fact] public async Task Nothing_is_read_until_a_phone_looks() {
        await Screen().TickAsync();
        Assert.Equal(0, _controls.Reads);
    }

    [Fact] public async Task Subscribing_sends_the_state_at_once_and_on_every_tick() {
        var screen = Screen();
        await screen.OnAsync(_phone, new SystemSub(true));
        await screen.TickAsync();
        Assert.Equal([_controls.State, _controls.State], _phone.Sent);
    }

    [Fact] public async Task Unsubscribing_stops_the_reading() {
        var screen = Screen();
        await screen.OnAsync(_phone, new SystemSub(true));
        await screen.OnAsync(_phone, new SystemSub(false));
        await screen.TickAsync();
        Assert.Equal(1, _controls.Reads);
    }

    [Fact] public async Task A_phone_that_has_gone_is_forgotten() {
        var screen = Screen();
        await screen.OnAsync(_phone, new SystemSub(true));
        _phone.FailSends = true;
        await screen.TickAsync();
        await screen.TickAsync();
        Assert.Equal(2, _controls.Reads);
    }

    [Fact] public async Task A_failed_read_is_survived() {
        var screen = Screen();
        _controls.FailReads = true;
        await screen.OnAsync(_phone, new SystemSub(true));
        _controls.FailReads = false;
        await screen.TickAsync();
        Assert.Single(_phone.Sent);
    }

    [Theory]
    [InlineData("wifi", 0)] [InlineData("wifi", 1)] [InlineData("bluetooth", 0)] [InlineData("mic_mute", 1)]
    [InlineData("brightness", 0)] [InlineData("brightness", 100)] [InlineData("power_mode", 0)] [InlineData("power_mode", 2)]
    public async Task Known_ops_in_range_are_applied_and_answered_with_the_state(string op, int value) {
        var screen = Screen();
        await screen.OnAsync(_phone, new SystemSub(true));
        await screen.OnAsync(_phone, new SystemCmd(op, value));
        Assert.Equal([(op, value)], _controls.Sets);
        Assert.Equal(2, _phone.Sent.OfType<SystemState>().Count());
    }

    [Theory]
    [InlineData("wifi", 2)] [InlineData("bluetooth", -1)] [InlineData("mic_mute", 5)]
    [InlineData("brightness", 101)] [InlineData("brightness", -1)] [InlineData("power_mode", 3)]
    [InlineData("airplane", 1)] [InlineData("shutdown", 0)] [InlineData("", 0)]
    public async Task Anything_else_is_refused(string op, int value) {
        await Screen().OnAsync(_phone, new SystemCmd(op, value));
        Assert.Empty(_controls.Sets);
        Assert.IsType<Error>(_phone.Sent.Single());
    }

    [Fact] public async Task A_change_that_fails_says_so_and_sends_the_truth() {
        var screen = Screen();
        await screen.OnAsync(_phone, new SystemSub(true));
        _controls.FailSets = true;
        await screen.OnAsync(_phone, new SystemCmd("wifi", 0));
        Assert.Collection(_phone.Sent, m => Assert.IsType<SystemState>(m), m => Assert.IsType<Error>(m), m => Assert.IsType<SystemState>(m));
    }
}
