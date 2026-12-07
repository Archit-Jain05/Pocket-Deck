namespace Deck.Core.Tests;

public class StuckSendTests
{
    sealed class Stuck : MemoryStream
    {
        public override ValueTask WriteAsync(ReadOnlyMemory<byte> buffer, CancellationToken ct = default) => new(new TaskCompletionSource().Task);
        public override Task WriteAsync(byte[] buffer, int offset, int count, CancellationToken ct) => new TaskCompletionSource().Task;
    }

    [Fact] public async Task A_send_that_never_finishes_gives_up_so_it_cannot_hold_up_the_others() {
        var phone = new StreamConnection("bt-1", new Stuck(), TimeSpan.FromMilliseconds(50));
        await Assert.ThrowsAsync<TimeoutException>(() => phone.SendAsync(new BudsSub(true)));
        await Assert.ThrowsAsync<TimeoutException>(() => phone.SendAsync(new BudsSub(true))); // and the next isn't left queued behind it
    }
}
