namespace Deck.Core;

/// The Galaxy Buds on the laptop, whatever reads them.
public interface IBuds
{
    Task<BudsState> ReadAsync();
}

/// The phones looking at the Buds page: they get `buds_state` every few
/// seconds. Nothing is read while nobody looks.
public sealed class BudsScreen(IBuds buds)
{
    static readonly TimeSpan Every = TimeSpan.FromSeconds(5);

    readonly SemaphoreSlim _turn = new(1, 1);
    readonly HashSet<IConnection> _viewers = [];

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
                    _viewers.Remove(from);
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

    async Task SendAsync(IConnection[] to)
    {
        if (to.Length == 0) return;
        BudsState state;
        try { state = await buds.ReadAsync(); }
        catch (Exception) { return; } // the next tick tries again
        foreach (var c in to)
        {
            try { await c.SendAsync(state); }
            catch (Exception) { _viewers.Remove(c); }
        }
    }
}
