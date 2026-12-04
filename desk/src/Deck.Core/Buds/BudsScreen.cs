namespace Deck.Core;

/// The Galaxy Buds on the laptop, whatever reads them.
public interface IBuds
{
    Task<BudsState> ReadAsync();

    /// A setting already checked by BudsScreen.Allowed. Throws if the buds can't be reached.
    Task SetAsync(string op, int value);

    /// No phone is looking any more: let go of the buds.
    void Release();
}

/// The phones looking at the Buds page: they get `buds_state` every few
/// seconds. Nothing is read while nobody looks.
public sealed class BudsScreen(IBuds buds)
{
    static readonly TimeSpan Every = TimeSpan.FromSeconds(2); // a read is only what the buds last said

    readonly SemaphoreSlim _turn = new(1, 1);
    readonly HashSet<IConnection> _viewers = [];

    /// The only thing a phone may change, and the values it may give.
    public static bool Allowed(string op, int value) => op switch
    {
        "noise" => value is >= 0 and <= 2, // off, noise cancelling, ambient sound
        "equaliser" => value is >= 0 and <= 5,
        "touch" => value is 0 or 1, // off, on
        _ => false,
    };

    public async Task OnAsync(IConnection from, Msg m)
    {
        await _turn.WaitAsync();
        try
        {
            switch (m)
            {
                case BudsSub { On: true }:
                    _viewers.Add(from);
                    await SendAsync([from]);
                    break;
                case BudsSub:
                    Forget(from);
                    break;
                case BudsCmd c when !Allowed(c.Op, c.Value):
                    await from.SendAsync(new Error("That isn't something the buds can be set to."));
                    break;
                case BudsCmd c:
                    try { await buds.SetAsync(c.Op, c.Value); }
                    catch (Exception) { await from.SendAsync(new Error("The laptop couldn't reach the buds.")); }
                    await SendAsync([.. _viewers]);
                    break;
            }
        }
        finally { _turn.Release(); }
    }

    public async Task TickAsync()
    {
        await _turn.WaitAsync();
        try { await SendAsync([.. _viewers]); }
        finally { _turn.Release(); }
    }

    public async Task RunAsync(CancellationToken ct)
    {
        using var timer = new PeriodicTimer(Every);
        while (await timer.WaitForNextTickAsync(ct)) await TickAsync();
    }

    void Forget(IConnection c)
    {
        if (_viewers.Remove(c) && _viewers.Count == 0) buds.Release();
    }

    async Task SendAsync(IConnection[] to)
    {
        if (to.Length == 0) return;
        BudsState state;
        try { state = await buds.ReadAsync(); }
        catch (Exception) { return; } // the next tick tries again
        foreach (var c in to)
        {
            try { await c.SendAsync(state); }
            catch (Exception) { Forget(c); }
        }
    }
}
