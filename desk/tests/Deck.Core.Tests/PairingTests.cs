namespace Deck.Core.Tests;

public class PairingTests
{
    [Fact] public void Closed_until_opened() {
        var (_, pairing, _, _, _) = Make.Hub();
        Assert.False(pairing.IsOpen);
        Assert.Null(pairing.TryPair("000000", "S25"));
    }

    [Fact] public void Open_gives_a_six_digit_code() {
        var (_, pairing, _, _, _) = Make.Hub();
        Assert.Matches("^[0-9]{6}$", pairing.Open());
        Assert.True(pairing.IsOpen);
    }

    [Fact] public void Right_code_gives_a_token_and_closes_pairing() {
        var (_, pairing, _, _, _) = Make.Hub();
        var token = pairing.TryPair(pairing.Open(), "S25");
        Assert.NotNull(token);
        Assert.True(pairing.IsKnown(token));
        Assert.False(pairing.IsOpen);
    }

    [Fact] public void Five_wrong_codes_close_pairing() {
        var (_, pairing, _, _, _) = Make.Hub();
        var code = pairing.Open();
        var wrong = code == "000000" ? "111111" : "000000";
        for (var i = 0; i < 4; i++) Assert.Null(pairing.TryPair(wrong, "x"));
        Assert.True(pairing.IsOpen);
        Assert.Null(pairing.TryPair(wrong, "x"));
        Assert.False(pairing.IsOpen);
        Assert.Null(pairing.TryPair(code, "S25"));
    }

    [Fact] public void Code_expires_after_120_seconds() {
        var (_, pairing, _, clock, _) = Make.Hub();
        var code = pairing.Open();
        clock.Advance(TimeSpan.FromSeconds(119));
        Assert.True(pairing.IsOpen);
        clock.Advance(TimeSpan.FromSeconds(2));
        Assert.False(pairing.IsOpen);
        Assert.Null(pairing.TryPair(code, "S25"));
    }

    [Fact] public void Store_keeps_only_the_hash() {
        var path = Make.TempFile();
        var pairing = Make.Hub(path).Pairing;
        var token = pairing.TryPair(pairing.Open(), "S25")!;
        var text = File.ReadAllText(path);
        Assert.DoesNotContain(token, text);
        Assert.Contains("S25", text);
    }

    [Fact] public void Pairings_survive_a_restart() {
        var path = Make.TempFile();
        var first = Make.Hub(path).Pairing;
        var token = first.TryPair(first.Open(), "S25")!;
        Assert.True(Make.Hub(path).Pairing.IsKnown(token));
        Assert.False(Make.Hub(path).Pairing.IsKnown(token + "x"));
    }

    [Fact] public void Closing_pairing_turns_the_code_away() {
        var (_, pairing, _, _, _) = Make.Hub();
        var code = pairing.Open();
        pairing.Close();
        Assert.False(pairing.IsOpen);
        Assert.Null(pairing.TryPair(code, "S25"));
    }

    [Fact] public void Time_left_counts_down_and_is_zero_when_closed() {
        var (_, pairing, _, clock, _) = Make.Hub();
        Assert.Equal(TimeSpan.Zero, pairing.TimeLeft);
        pairing.Open();
        clock.Advance(TimeSpan.FromSeconds(30));
        Assert.Equal(TimeSpan.FromSeconds(90), pairing.TimeLeft);
        clock.Advance(TimeSpan.FromSeconds(100));
        Assert.Equal(TimeSpan.Zero, pairing.TimeLeft);
    }

    [Fact] public void A_damaged_pairing_file_starts_empty_instead_of_crashing() {
        var path = Make.TempFile();
        File.WriteAllText(path, "{ not json");
        var pairing = Make.Hub(path).Pairing;
        Assert.False(pairing.IsKnown("anything"));
        Assert.NotNull(pairing.TryPair(pairing.Open(), "S25")); // and pairing still works
    }

    [Fact] public void Token_is_32_bytes_base64url() {
        var (_, pairing, _, _, _) = Make.Hub();
        Assert.Matches("^[A-Za-z0-9_-]{43}$", pairing.TryPair(pairing.Open(), "S25"));
    }
}
