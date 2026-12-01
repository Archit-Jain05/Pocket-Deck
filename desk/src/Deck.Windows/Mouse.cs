using Deck.Core;
using Windows.Win32.UI.Input.KeyboardAndMouse;

namespace Deck.Windows;

/// The phone as a trackpad. A button held for a drag is released by itself
/// if the phone goes quiet (the link dropped mid-drag).
public sealed class Mouse : IDisposable
{
    static readonly TimeSpan HoldLimit = TimeSpan.FromSeconds(10);
    readonly Lock _gate = new();
    readonly System.Threading.Timer _release;
    bool _held;
    bool _switching; // Alt is down: the window switcher is open

    public Mouse() => _release = new System.Threading.Timer(_ => LetGo());

    /// The phone went quiet or Desk is closing: nothing stays pressed.
    void LetGo()
    {
        lock (_gate)
        {
            EndSwitch(cancel: false);
            Release();
        }
    }

    /// [m] must have passed MouseRule.Check. Scroll: Dx/Dy are wheel units (120 a notch).
    public void Apply(MouseCmd m)
    {
        lock (_gate)
        {
            switch (m.Op)
            {
                case "move": Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_MOVE, m.Dx, m.Dy); break;
                case "scroll":
                    if (m.Dy != 0) Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_WHEEL, data: m.Dy);
                    if (m.Dx != 0) Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_HWHEEL, data: m.Dx);
                    break;
                case "zoom": // Ctrl + wheel, as a pinch on the laptop's touchpad does
                    WindowCommands.Send([WindowCommands.Key(VIRTUAL_KEY.VK_CONTROL, up: false)]);
                    Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_WHEEL, data: m.Dy);
                    WindowCommands.Send([WindowCommands.Key(VIRTUAL_KEY.VK_CONTROL, up: true)]);
                    break;
                case "left": Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_LEFTDOWN); Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_LEFTUP); break;
                case "right": Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_RIGHTDOWN); Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_RIGHTUP); break;
                case "down": Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_LEFTDOWN); _held = true; break;
                case "up": Release(); break;
                case "switch": // Alt held, Tab per step (Shift+Tab backwards)
                    if (m.Dx == 0) break;
                    if (!_switching) { WindowCommands.Send([WindowCommands.Key(VIRTUAL_KEY.VK_MENU, up: false)]); _switching = true; }
                    if (m.Dx < 0) Input.Press([0x10 /* Shift */, 0x09 /* Tab */]);
                    else Input.Press([0x09]);
                    break;
                case "switch_end": EndSwitch(cancel: false); break;
                case "switch_cancel": EndSwitch(cancel: true); break;
            }
            if (_held || _switching) _release.Change(HoldLimit, Timeout.InfiniteTimeSpan);
        }
    }

    void EndSwitch(bool cancel)
    {
        if (!_switching) return;
        _switching = false;
        if (cancel) Input.Press([0x1B /* Esc */]);
        WindowCommands.Send([WindowCommands.Key(VIRTUAL_KEY.VK_MENU, up: true)]);
    }

    void Release()
    {
        lock (_gate)
        {
            if (!_held) return;
            _held = false;
            Send(MOUSE_EVENT_FLAGS.MOUSEEVENTF_LEFTUP);
        }
    }

    static void Send(MOUSE_EVENT_FLAGS flags, int dx = 0, int dy = 0, int data = 0) => WindowCommands.Send(
    [
        new INPUT
        {
            type = INPUT_TYPE.INPUT_MOUSE,
            Anonymous = { mi = new MOUSEINPUT { dx = dx, dy = dy, mouseData = unchecked((uint)data), dwFlags = flags } },
        },
    ]);

    public void Dispose()
    {
        LetGo();
        _release.Dispose();
    }
}
