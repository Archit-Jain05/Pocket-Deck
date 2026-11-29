using Microsoft.Extensions.Time.Testing;

namespace Deck.Core.Tests;

sealed class FakeConn(string id) : IConnection
{
    public string Id => id;
    public List<Msg> Sent { get; } = [];
    public bool Closed { get; private set; }
    public bool FailSends { get; set; }
    public Task SendAsync(Msg m) { if (FailSends) throw new IOException("gone"); Sent.Add(m); return Task.CompletedTask; }
    public void Close() => Closed = true;
}

sealed class FakeHandler : ICommandHandler
{
    public List<(IConnection From, Msg M)> Commands { get; } = [];
    public List<IConnection> Paired { get; } = [];
    public Task OnCommandAsync(IConnection from, Msg m) { Commands.Add((from, m)); return Task.CompletedTask; }
    public Task OnPairedAsync(IConnection c) { Paired.Add(c); return Task.CompletedTask; }
}

static class Make
{
    public static string TempFile() => Path.Combine(Path.GetTempPath(), $"paired-{Guid.NewGuid():N}.json");

    public static (Hub Hub, PairingStore Pairing, FakeHandler Handler, FakeTimeProvider Clock, FakeConn A) Hub(string? path = null)
    {
        var clock = new FakeTimeProvider(DateTimeOffset.Parse("2026-11-29T12:00:00Z"));
        var pairing = new PairingStore(path ?? TempFile(), clock);
        var handler = new FakeHandler();
        return (new Hub(pairing, handler, "LOQ"), pairing, handler, clock, new FakeConn("a"));
    }
}
