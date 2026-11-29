namespace Deck.Core;

public interface IConnection
{
    string Id { get; }
    Task SendAsync(Msg m);
    void Close();
}
