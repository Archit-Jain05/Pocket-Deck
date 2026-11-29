using Deck.Core;

namespace Desk;

/// Commands from paired devices. Later tasks add windows, apps, keys and volume.
public sealed class Handler : ICommandHandler
{
    public async Task OnCommandAsync(IConnection from, Msg m)
    {
        switch (m)
        {
            case AppsGet:
                await from.SendAsync(new Apps([]));
                break;
        }
    }

    public Task OnPairedAsync(IConnection c) => Task.CompletedTask;
}
