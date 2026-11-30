namespace Deck.Core;

/// Every connection, whatever the link. Gatekeeps pairing, then hands
/// commands from paired connections to the handler.
public sealed class Hub(PairingStore pairing, ICommandHandler handler, string laptopName)
{
    sealed class Client { public bool Paired; public bool Subscribed; }

    readonly Lock _gate = new();
    readonly Dictionary<IConnection, Client> _clients = [];

    public int Subscribers { get { lock (_gate) return _clients.Values.Count(c => c.Paired && c.Subscribed); } }

    /// Still connected (a closed one is forgotten).
    public bool IsOpen(IConnection c) { lock (_gate) return _clients.ContainsKey(c); }

    public async Task OnLineAsync(IConnection c, string line)
    {
        Msg m;
        try { m = Protocol.Parse(line); }
        catch (ProtocolException) { return; }

        Client client;
        lock (_gate)
        {
            if (!_clients.TryGetValue(c, out client!)) _clients[c] = client = new Client();
        }

        if (!client.Paired)
        {
            switch (m)
            {
                case Hello { V: not Protocol.Version }:
                    await c.SendAsync(new Denied("version"));
                    break;
                case Hello { Token: { } token } when pairing.IsKnown(token):
                    await AcceptAsync(c, client, token);
                    break;
                case Hello h:
                    await c.SendAsync(new Denied(h.Token is null ? "pair" : "token"));
                    break;
                case Pair p when pairing.TryPair(p.Code, p.Device) is { } newToken:
                    await AcceptAsync(c, client, newToken);
                    break;
                case Pair:
                    await c.SendAsync(new Denied("pair"));
                    break;
            }
            return;
        }

        switch (m)
        {
            case StatsSub s: client.Subscribed = s.On; break;
            case Hello or Pair: break;
            default: await handler.OnCommandAsync(c, m); break;
        }
    }

    async Task AcceptAsync(IConnection c, Client client, string token)
    {
        client.Paired = true;
        await c.SendAsync(new Welcome(Protocol.Version, laptopName, token));
        await handler.OnPairedAsync(c);
    }

    public void OnClosed(IConnection c)
    {
        lock (_gate) _clients.Remove(c);
    }

    /// Sends to paired connections. One that fails is closed and forgotten.
    public async Task BroadcastAsync(Msg m)
    {
        IConnection[] paired;
        lock (_gate) paired = [.. _clients.Where(kv => kv.Value.Paired).Select(kv => kv.Key)];
        foreach (var c in paired)
        {
            try { await c.SendAsync(m); }
            catch (Exception)
            {
                OnClosed(c);
                c.Close();
            }
        }
    }
}
