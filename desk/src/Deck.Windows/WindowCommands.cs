using Deck.Core;
using Windows.Win32;
using Windows.Win32.Foundation;
using Windows.Win32.UI.Input.KeyboardAndMouse;
using Windows.Win32.UI.WindowsAndMessaging;

namespace Deck.Windows;

public sealed class WindowCommands
{
    /// Brings a listed window to the front or minimises it. False, and
    /// nothing touched, if the handle wasn't in the last list or is gone.
    /// Throws ArgumentException for an unknown op.
    public unsafe bool Apply(long hwnd, string op, IReadOnlyList<WinItem> lastList)
    {
        var h = new HWND((void*)(nint)hwnd);
        if (!WindowOp.ShouldApply(hwnd, lastList, PInvoke.IsWindow(h))) return false;

        var minimised = PInvoke.IsIconic(h);
        switch (WindowOp.Decide(op, PInvoke.GetForegroundWindow() == h, minimised))
        {
            case "minimise":
                PInvoke.ShowWindow(h, SHOW_WINDOW_CMD.SW_MINIMIZE);
                return true;
            case "close":
                // Asks, like the title bar's ×: an app with unsaved work can still say "Save changes?".
                PInvoke.PostMessage(h, PInvoke.WM_CLOSE, default, default);
                return true;
        }

        if (minimised) PInvoke.ShowWindow(h, SHOW_WINDOW_CMD.SW_RESTORE);
        // Windows only lets the process that had the last input take focus.
        // A no-op mouse input makes that us without touching the game's keys;
        // if it isn't enough, the documented Alt press.
        Send([new INPUT { type = INPUT_TYPE.INPUT_MOUSE }]);
        if (!PInvoke.SetForegroundWindow(h))
        {
            Send([Key(VIRTUAL_KEY.VK_MENU, up: false), Key(VIRTUAL_KEY.VK_MENU, up: true)]);
            PInvoke.SetForegroundWindow(h);
        }
        return true;
    }

    internal static unsafe void Send(INPUT[] inputs) => PInvoke.SendInput(inputs, sizeof(INPUT));

    internal static INPUT Key(VIRTUAL_KEY vk, bool up) => new()
    {
        type = INPUT_TYPE.INPUT_KEYBOARD,
        Anonymous = { ki = new KEYBDINPUT { wVk = vk, dwFlags = up ? KEYBD_EVENT_FLAGS.KEYEVENTF_KEYUP : 0 } },
    };
}
