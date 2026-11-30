namespace Deck.Core.Tests;

public class LaunchMatchTests
{
    static WinItem W(long hwnd, string exe, bool active = false) => new(hwnd, "t", exe, "k", active, false);

    [Fact] public void A_store_app_is_found_by_its_app_id() {
        var picked = LaunchMatch.Pick(null, "WhatsApp!App", [W(1, "ApplicationFrameHost.exe"), W(2, "WhatsApp.exe")], h => h == 2 ? "WhatsApp!App" : null);
        Assert.Equal(2, picked?.Hwnd);
    }

    [Fact] public void A_program_is_found_by_its_exe_whatever_the_case() =>
        Assert.Equal(5, LaunchMatch.Pick("chrome.exe", null, [W(4, "Code.exe"), W(5, "Chrome.EXE")], _ => null)?.Hwnd);

    [Fact] public void With_no_match_the_only_new_window_is_taken_even_in_the_back() {
        // Control Panel's shortcut names no program; its window (explorer.exe) may not get the focus.
        Assert.Equal(9, LaunchMatch.Pick(null, null, [W(9, "explorer.exe", active: false)], _ => null)?.Hwnd);
        Assert.Equal(9, LaunchMatch.Pick("control.exe", null, [W(9, "explorer.exe", active: true)], _ => null)?.Hwnd);
    }

    [Fact] public void It_does_not_guess_in_the_first_seconds_when_a_splash_screen_may_be_up() =>
        Assert.Null(LaunchMatch.Pick("studio64.exe", null, [W(9, "splash.exe", active: true)], _ => null, mayGuess: false));

    [Fact] public void Without_a_match_it_does_not_guess_between_several_new_windows() {
        Assert.Null(LaunchMatch.Pick("control.exe", null, [W(9, "explorer.exe", active: true), W(10, "notepad.exe")], _ => null));
        Assert.Null(LaunchMatch.Pick("chrome.exe", null, [], _ => null));
    }

    [Theory]
    [InlineData(@"C:\Users\a\AppData\Roaming\Microsoft\Windows\Start Menu\Programs\Steam\Counter-Strike 2.url", false)]
    [InlineData(@"C:\ProgramData\Microsoft\Windows\Start Menu\Programs\Google Chrome.lnk", true)]
    [InlineData(@"shell:AppsFolder\5319275A.WhatsAppDesktop_cv1g1gvanyjgm!App", true)]
    public void Games_from_url_shortcuts_are_left_as_they_open(string path, bool maximise) =>
        Assert.Equal(maximise, LaunchMatch.ShouldMaximise(path));
}
