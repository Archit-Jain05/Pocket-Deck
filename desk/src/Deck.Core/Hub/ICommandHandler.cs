namespace Deck.Core;

public interface ICommandHandler
{
    /// A command from a paired connection.
    Task OnCommandAsync(IConnection from, Msg m);

    /// A connection was just accepted: send it the current state.
    Task OnPairedAsync(IConnection c);
}
