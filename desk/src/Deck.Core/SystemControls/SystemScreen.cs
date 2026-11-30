namespace Deck.Core;

/// The laptop's quick settings, whatever reads and changes them.
public interface ISystemControls
{
    Task<SystemState> ReadAsync();

    /// The op and value are already checked. Throws if the laptop can't.
    Task SetAsync(string op, int value);
}

/// The phones looking at the System controls page: they get `system_state`
/// every 2 s and after each change. Nothing is read while nobody looks.
public sealed class SystemScreen(ISystemControls controls)
{
    static readonly TimeSpan Every = TimeSpan.FromSeconds(2);

    readonly SemaphoreSlim _turn = new(1, 1); // one read or change at a time, so no stale state overtakes a newer one
    readonly HashSet<IConnection> _viewers = [];

    /// The only things a phone may change, and the values it may give.
    public static bool Allowed(string op, int value) => op switch
    {
        "wifi" or "bluetooth" or "mic_mute" => value is 0 or 1,
        "brightness" => value is >= 0 and <= 100,
        "power_mode" => value is >= 0 and <= 2, // best efficiency, balanced, best performance
        _ => false,
    };

    /// A `system_sub` or `system_set` from a paired phone.
    public async Task OnAsync(IConnection from, Msg m)
    {
        await _turn.WaitAsync();
        try
        {
            switch (m)
            {
                case SystemSub { On: true }:
                    _viewers.Add(from);
                    await SendStateAsync([from]);
                    break;
                case SystemSub:
                    _viewers.Remove(from);
                    break;
                case SystemCmd c when !Allowed(c.Op, c.Value):
                    await from.SendAsync(new Error("That system control isn't supported."));
                    break;
                case SystemCmd c:
                    try { await controls.SetAsync(c.Op, c.Value); }
                    catch (Exception) { await from.SendAsync(new Error("The laptop couldn't change that.")); }
                    await SendStateAsync([.. _viewers]);
                    break;
            }
        }
        finally { _turn.Release(); }
    }

    public async Task TickAsync()
    {
        await _turn.WaitAsync();
        try { await SendStateAsync([.. _viewers]); }
        finally { _turn.Release(); }
    }

    public async Task RunAsync(CancellationToken ct)
    {
        using var timer = new PeriodicTimer(Every);
        while (await timer.WaitForNextTickAsync(ct)) await TickAsync();
    }

    async Task SendStateAsync(IConnection[] to)
    {
        if (to.Length == 0) return;
        SystemState state;
        try { state = await controls.ReadAsync(); }
        catch (Exception) { return; } // the next tick tries again
        foreach (var c in to)
        {
            // A phone that has gone is forgotten here: its connection no longer takes writes.
            try { await c.SendAsync(state); }
            catch (Exception) { _viewers.Remove(c); }
        }
    }
}
