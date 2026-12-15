using System.Windows.Input;
using H.NotifyIcon;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;

namespace Desk;

/// <summary>The WinUI side: a tray icon that is always there, and a window it opens.</summary>
public sealed partial class App : Application
{
    readonly DeskHost _host;
    readonly EventWaitHandle _openedAgain;
    MainWindow? _window;
    TaskbarIcon? _tray;
    RegisteredWaitHandle? _wait;

    public App(DeskHost host, EventWaitHandle openedAgain)
    {
        (_host, _openedAgain) = (host, openedAgain);
        InitializeComponent();
        UnhandledException += (_, e) => { DeskLog.Line($"UI: {e.Exception}"); e.Handled = true; }; // the phone link must outlive a UI slip
    }

    protected override void OnLaunched(LaunchActivatedEventArgs args)
    {
        _window = new MainWindow(_host, Quit);
        AddTray();
        // Opening Desk while it runs brings the window up.
        var ui = DispatcherQueue.GetForCurrentThread();
        _wait = ThreadPool.RegisterWaitForSingleObject(_openedAgain, (_, _) => ui.TryEnqueue(() => _window.Open()), null, Timeout.Infinite, executeOnlyOnce: false);
    }

    void AddTray()
    {
        var isGame = Item("This is a game", () => _host.Games.Mark(isGame: true));
        var notGame = Item("Not a game", () => _host.Games.Mark(isGame: false));
        var menu = new MenuFlyout();
        menu.Items.Add(Item("Open PocketDesk", () => _window!.Open()));
        menu.Items.Add(Item("Pair a device", () => { _window!.Open(); _window.Pair(); }));
        menu.Items.Add(Item("Refresh connection", _host.Refresh));
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(isGame);
        menu.Items.Add(notGame);
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(Item("Open settings folder", _host.OpenSettingsFolder));
        menu.Items.Add(new MenuFlyoutSeparator());
        menu.Items.Add(Item("Quit", Quit));

        using var ico = typeof(App).Assembly.GetManifestResourceStream("Desk.desk.ico")!;
        _tray = new TaskbarIcon
        {
            Icon = new System.Drawing.Icon(ico, 32, 32),
            ToolTipText = _host.AdbFound ? "PocketDesk" : "PocketDesk (adb not found: USB off)",
            ContextFlyout = menu,
            ContextMenuMode = ContextMenuMode.PopupMenu,
            NoLeftClickDelay = true,
            LeftClickCommand = new Run(() => _window!.Open()),
            // The app that was in front before the tray was clicked names the two game items.
            RightClickCommand = new Run(() =>
            {
                var exe = _host.Games.LastForegroundExe;
                isGame.Text = exe is null ? "This is a game" : $"{exe} is a game";
                notGame.Text = exe is null ? "Not a game" : $"{exe} is not a game";
            }),
        };
        _tray.ForceCreate();
    }

    static MenuFlyoutItem Item(string text, Action run) => new() { Text = text, Command = new Run(run) };

    void Quit()
    {
        _wait?.Unregister(null);
        _tray?.Dispose();
        _window?.Shut();
        Exit();
    }

    /// <summary>The popup tray menu runs commands, not click events.</summary>
    sealed class Run(Action action) : ICommand
    {
        public event EventHandler? CanExecuteChanged { add { } remove { } }
        public bool CanExecute(object? parameter) => true;
        public void Execute(object? parameter) => action();
    }
}
