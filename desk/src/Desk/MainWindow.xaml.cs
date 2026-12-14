using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Windows.Graphics;

namespace Desk;

/// <summary>Status, pairing and the game marks. Closing it only hides it: PocketDeck stays in the tray.</summary>
public sealed partial class MainWindow : Window
{
    readonly DeskHost _host;
    readonly Action _quit;
    readonly DispatcherTimer _tick = new() { Interval = TimeSpan.FromMilliseconds(500) };
    string? _code;
    bool _shutting;

    public MainWindow(DeskHost host, Action quit)
    {
        (_host, _quit) = (host, quit);
        InitializeComponent();
        Title = "PocketDeck";
        AppWindow.TitleBar.PreferredTheme = TitleBarTheme.Dark;
        AppWindow.SetIcon(Path.Combine(AppContext.BaseDirectory, "desk.ico"));
        AppWindow.Closing += (_, e) =>
        {
            if (_shutting) return;
            e.Cancel = true;
            EndPairing();
            _tick.Stop(); // nothing to keep up to date while hidden
            AppWindow.Hide();
        };
        _tick.Tick += (_, _) => Refresh();
    }

    public void Open()
    {
        if (!AppWindow.IsVisible)
        {
            var scale = GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0;
            // Centred, and never taller than the screen (150% scaling on a small one).
            var area = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary).WorkArea;
            var (w, h) = (Math.Min((int)(480 * scale), area.Width), Math.Min((int)(760 * scale), area.Height));
            AppWindow.MoveAndResize(new RectInt32(area.X + (area.Width - w) / 2, area.Y + (area.Height - h) / 2, w, h));
        }
        AppWindow.Show();
        if (AppWindow.Presenter is OverlappedPresenter { State: OverlappedPresenterState.Minimized } p) p.Restore();
        Activate();
        Refresh();
        _tick.Start();
    }

    public void Shut()
    {
        _shutting = true;
        _tick.Stop();
        Close();
    }

    /// <summary>A fresh code, or the one already showing.</summary>
    public void Pair()
    {
        _code ??= _host.Pairing.Open();
        Code.Text = $"{_code[..3]} {_code[3..]}";
        Pairing.Visibility = Visibility.Visible;
        Refresh();
    }

    void EndPairing()
    {
        if (_code is null) return;
        _code = null;
        _host.Pairing.Close(); // cancels; after a pairing it's already closed
        Pairing.Visibility = Visibility.Collapsed;
    }

    void Refresh()
    {
        var phones = _host.Phones;
        Status.Severity = phones > 0 ? InfoBarSeverity.Success : InfoBarSeverity.Informational;
        Status.Title = phones switch { 0 => "No phone connected", 1 => "Phone connected", _ => $"{phones} devices connected" };
        Status.Message = phones > 0 ? "" : "Open PocketDeck on the phone.";
        Bluetooth.Text = _host.BluetoothUp ? "Bluetooth: ready for a paired phone" : "Bluetooth: off or not ready (retrying every 5 seconds)";
        Usb.Text = _host.AdbFound ? "USB: ready (needs USB debugging on the phone)" : "USB: off (adb not found)";
        if (_code is not null)
        {
            var left = _host.Pairing.TimeLeft;
            if (left == TimeSpan.Zero) EndPairing(); // paired, expired, or five wrong tries
            else Left.Text = $"Works for {left:m\\:ss} more, for one device.";
        }
        var exe = _host.Games.LastForegroundExe;
        Front.Text = exe is null ? "Play or switch to an app to mark it here." : $"Last app in front: {exe}";
        IsGame.IsEnabled = NotGame.IsEnabled = exe is not null;
    }

    void Refresh_Click(object sender, RoutedEventArgs e) { _host.Refresh(); Refresh(); }
    void Pair_Click(object sender, RoutedEventArgs e) => Pair();
    void CancelPair_Click(object sender, RoutedEventArgs e) => EndPairing();
    void IsGame_Click(object sender, RoutedEventArgs e) => _host.Games.Mark(isGame: true);
    void NotGame_Click(object sender, RoutedEventArgs e) => _host.Games.Mark(isGame: false);
    void Folder_Click(object sender, RoutedEventArgs e) => _host.OpenSettingsFolder();
    void Quit_Click(object sender, RoutedEventArgs e) => _quit();

    [System.Runtime.InteropServices.DllImport("user32.dll")]
    static extern uint GetDpiForWindow(IntPtr hwnd);
}
