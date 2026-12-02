using Deck.Core;
using Windows.Win32;
using Windows.Win32.Foundation;
using Windows.Win32.Graphics.Dwm;
using Windows.Win32.Graphics.Gdi;
using Windows.Win32.UI.Input.KeyboardAndMouse;
using Windows.Win32.UI.WindowsAndMessaging;

namespace Deck.Windows;

public sealed class WindowCommands(WindowsTerminalTabs? tabs = null)
{
    /// Brings a listed window to the front, minimises, closes or snaps it.
    /// False, and nothing touched, if the handle wasn't in the last list or
    /// is gone. Throws ArgumentException for an unknown op.
    public unsafe bool Apply(long hwnd, string op, int? tab, IReadOnlyList<WinItem> lastList)
    {
        var h = new HWND((void*)(nint)hwnd);
        if (!WindowOp.ShouldApply(hwnd, tab, lastList, PInvoke.IsWindow(h))) return false;
        if (tab is { } index)
        {
            if (tabs is null) return false;
            if (op == "close") return tabs.Close(hwnd, index); // the tab, not the terminal
            if (op is "toggle" or "front")
            {
                // Tapping the tab that is showing in front hides the window, like any tile.
                var showing = tabs.Of(hwnd).ElementAtOrDefault(index)?.Selected ?? false;
                if (!showing)
                {
                    if (!tabs.Select(hwnd, index)) return false;
                    op = "front";
                }
            }
        }

        var minimised = PInvoke.IsIconic(h);
        var decided = WindowOp.Decide(op, PInvoke.GetForegroundWindow() == h, minimised);
        switch (decided)
        {
            case "minimise":
                PInvoke.ShowWindow(h, SHOW_WINDOW_CMD.SW_MINIMIZE);
                return true;
            case "close":
                // Asks, like the title bar's ×: an app with unsaved work can still say "Save changes?".
                PInvoke.PostMessage(h, PInvoke.WM_CLOSE, default, default);
                return true;
            case "maximise":
                PInvoke.ShowWindow(h, SHOW_WINDOW_CMD.SW_MAXIMIZE);
                Front(h);
                return true;
            case var layout when SnapLayout.IsSnap(layout):
                Snap(h, layout);
                Front(h);
                return true;
        }

        if (minimised) PInvoke.ShowWindow(h, SHOW_WINDOW_CMD.SW_RESTORE);
        Front(h);
        return true;
    }

    /// Puts the window's visible frame exactly on [layout] of the screen it's on.
    static unsafe void Snap(HWND h, string layout)
    {
        if (PInvoke.IsIconic(h) || PInvoke.IsZoomed(h)) PInvoke.ShowWindow(h, SHOW_WINDOW_CMD.SW_RESTORE);
        var info = new MONITORINFO { cbSize = (uint)sizeof(MONITORINFO) };
        if (!PInvoke.GetMonitorInfo(PInvoke.MonitorFromWindow(h, MONITOR_FROM_FLAGS.MONITOR_DEFAULTTONEAREST), ref info)) return;
        var target = SnapLayout.Rect(layout, ToBox(info.rcWork));

        // The window rect includes invisible resize borders; the DWM frame is what you see.
        if (!PInvoke.GetWindowRect(h, out var window)) return;
        RECT visible;
        var place = PInvoke.DwmGetWindowAttribute(h, DWMWINDOWATTRIBUTE.DWMWA_EXTENDED_FRAME_BOUNDS, &visible, (uint)sizeof(RECT)).Succeeded
            ? SnapLayout.Adjust(target, ToBox(window), ToBox(visible))
            : target;
        PInvoke.SetWindowPos(h, HWND.Null, place.X, place.Y, place.W, place.H, SET_WINDOW_POS_FLAGS.SWP_NOZORDER | SET_WINDOW_POS_FLAGS.SWP_NOACTIVATE);
    }

    static Box ToBox(RECT r) => new(r.left, r.top, r.right - r.left, r.bottom - r.top);

    /// Windows only lets the process that had the last input take focus.
    /// A no-op mouse input makes that us without touching the game's keys;
    /// if it isn't enough, the documented Alt press.
    static void Front(HWND h)
    {
        Send([new INPUT { type = INPUT_TYPE.INPUT_MOUSE }]);
        if (PInvoke.SetForegroundWindow(h)) return;
        Send([Key(VIRTUAL_KEY.VK_MENU, up: false), Key(VIRTUAL_KEY.VK_MENU, up: true)]);
        PInvoke.SetForegroundWindow(h);
    }

    internal static unsafe void Send(INPUT[] inputs) => PInvoke.SendInput(inputs, sizeof(INPUT));

    internal static INPUT Key(VIRTUAL_KEY vk, bool up) => new()
    {
        type = INPUT_TYPE.INPUT_KEYBOARD,
        Anonymous = { ki = new KEYBDINPUT { wVk = vk, dwFlags = up ? KEYBD_EVENT_FLAGS.KEYEVENTF_KEYUP : 0 } },
    };
}
