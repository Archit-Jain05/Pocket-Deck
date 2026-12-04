namespace Deck.Core;

/// The Galaxy Buds on the laptop, whatever reads them.
public interface IBuds
{
    Task<BudsState> ReadAsync();

    /// 0 off, 1 noise cancelling, 2 ambient sound. Throws if the buds can't be reached.
    Task SetNoiseAsync(int mode);
}

/// The phones looking at the Buds page: they get `buds_state` every few
/// seconds. Nothing is read while nobody looks.
public sealed class BudsScreen(IBuds buds)
{
    static readonly TimeSpan Every = TimeSpan.FromSeconds(5);

    readonly SemaphoreSlim _turn = new(1, 1);
    readonly HashSet<IConnection> _viewers = [];

    /// The only thing a phone may change, and the values it may give.
    public static bool Allowed(string op, int value) => op == "noise" && value is >= 0 and <= 2;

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
                case BudsCmd c when !Allowed(c.Op, c.Value):
                    await from.SendAsync(new Error("That isn't something the buds can be set to."));
                    break;
                case BudsCmd c:
                    try { await buds.SetNoiseAsync(c.Value); }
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
