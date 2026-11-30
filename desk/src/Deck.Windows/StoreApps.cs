namespace Deck.Windows;

/// Store (packaged) apps from the shell's apps folder, the list Start shows:
/// WhatsApp, Settings, Netflix... Their app IDs contain '!'; everything else
/// there is already covered by Start-menu shortcuts.
public static class StoreApps
{
    public static IReadOnlyList<(string name, string appId)> List()
    {
        var found = new List<(string, string)>();
        // The shell's COM objects want a single-threaded apartment.
        var thread = new Thread(() =>
        {
            try
            {
                dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application")!)!;
                dynamic folder = shell.NameSpace("shell:AppsFolder");
                foreach (dynamic item in folder.Items())
                {
                    string path = item.Path, name = item.Name;
                    if (path.Contains('!') && name.Length > 0) found.Add((name, path));
                }
            }
            catch (Exception)
            {
                // no shell to ask: shortcuts only
            }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        return thread.Join(TimeSpan.FromSeconds(10)) ? found : [];
    }
}
