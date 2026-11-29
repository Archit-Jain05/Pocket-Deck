namespace Deck.Core.Tests;

public class AppCatalogTests
{
    const string Common = @"C:\ProgramData\Microsoft\Windows\Start Menu\Programs";
    const string User = @"C:\Users\a\AppData\Roaming\Microsoft\Windows\Start Menu\Programs";

    static readonly (string, string)[] Shortcuts =
    [
        (Common, Common + @"\Google Chrome.lnk"),
        (Common, Common + @"\Steam\Steam.lnk"),
        (Common, Common + @"\Steam\Uninstall Steam.lnk"),
        (Common, Common + @"\VLC\Documentation\ReadMe.lnk"),
        (Common, Common + @"\Tool\Tool Help.lnk"),
        (User, User + @"\Discord Inc\Discord.lnk"),
        (User, User + @"\Steam\Counter-Strike 2.url"),
        (Common, Common + @"\Notepad++.lnk"),
        (User, User + @"\Notepad++.lnk"),
    ];

    [Fact] public void Ids_are_stable_across_scans_in_any_order() => Assert.Equal(
        AppCatalog.Build(Shortcuts, User).Select(a => a.Id).Order(),
        AppCatalog.Build(Shortcuts.Reverse(), User).Select(a => a.Id).Order());

    [Fact] public void Same_input_gives_the_same_ids() {
        var a = AppCatalog.Build(Shortcuts, User);
        var b = AppCatalog.Build([.. Shortcuts], User);
        Assert.Equal(a, b);
        Assert.All(a, e => Assert.Matches("^[0-9a-f]{12}$", e.Id));
    }

    [Fact] public void User_start_menu_wins_a_name_clash() {
        var npp = AppCatalog.Build(Shortcuts, User).Single(a => a.Name == "Notepad++");
        Assert.StartsWith(User, npp.Path);
    }

    [Fact] public void User_start_menu_wins_whatever_the_order() {
        var npp = AppCatalog.Build(Shortcuts.Reverse(), User).Single(a => a.Name == "Notepad++");
        Assert.StartsWith(User, npp.Path);
    }

    [Fact] public void Uninstallers_readmes_and_help_are_left_out() {
        var names = AppCatalog.Build(Shortcuts, User).Select(a => a.Name).ToList();
        Assert.DoesNotContain("Uninstall Steam", names);
        Assert.DoesNotContain("ReadMe", names);
        Assert.DoesNotContain("Tool Help", names);
    }

    [Fact] public void Sorted_by_name_with_url_shortcuts_kept() => Assert.Equal(
        ["Counter-Strike 2", "Discord", "Google Chrome", "Notepad++", "Steam"],
        AppCatalog.Build(Shortcuts, User).Select(a => a.Name));

    [Fact] public void Find_returns_null_for_an_unknown_id() {
        var all = AppCatalog.Build(Shortcuts, User);
        Assert.Null(AppCatalog.Find(all, "000000000000"));
        Assert.Equal("Discord", AppCatalog.Find(all, all.Single(a => a.Name == "Discord").Id)!.Name);
    }
}
