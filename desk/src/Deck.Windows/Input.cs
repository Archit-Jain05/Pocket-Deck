using Deck.Core;
using Windows.Win32.UI.Input.KeyboardAndMouse;

namespace Deck.Windows;

public static class Input
{
    // Keys Windows reads as their numpad twins unless marked extended.
    static readonly HashSet<ushort> Extended = [0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2D, 0x2E, 0x5B, 0x5D, 0x6F, 0x90];

    /// Presses the keys down in order and releases them in reverse, in one SendInput.
    public static void Press(IReadOnlyList<ushort> vks)
    {
        var inputs = new INPUT[vks.Count * 2];
        for (var i = 0; i < vks.Count; i++)
        {
            inputs[i] = Key(vks[i], up: false);
            inputs[^(i + 1)] = Key(vks[i], up: true);
        }
        WindowCommands.Send(inputs);
    }

    public static void Media(string op) => Press([KeyCombo.MediaKey(op)]);

    static INPUT Key(ushort vk, bool up)
    {
        var input = WindowCommands.Key((VIRTUAL_KEY)vk, up);
        if (Extended.Contains(vk)) input.Anonymous.ki.dwFlags |= KEYBD_EVENT_FLAGS.KEYEVENTF_EXTENDEDKEY;
        return input;
    }
}
