using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.Principal;
using Deck.Core;

namespace Deck.Windows;

/// Key presses while Windows is showing its secure desktop, where SendInput from here
/// goes nowhere: they are handed to the SYSTEM helper (src/SecureKeys), if it is installed.
public static class LockScreen
{
    static readonly object One = new();

    public static bool Showing
    {
        get
        {
            var desktop = OpenInputDesktop(0, false, 1 /* DESKTOP_READOBJECTS */);
            if (desktop == 0) return true;
            CloseDesktop(desktop);
            return false;
        }
    }

    public static void Press(IReadOnlyList<ushort> vks)
    {
        var message = SecureKeys.Encode(vks);
        if (message.Length == 0) return;
        lock (One)
        {
            try
            {
                using var pipe = new NamedPipeClientStream(".", SecureKeys.Pipe, PipeDirection.InOut);
                pipe.Connect(500);
                // A password goes down this pipe: only to a helper that really is SYSTEM.
                if (pipe.GetAccessControl().GetOwner(typeof(SecurityIdentifier)) is not SecurityIdentifier owner
                    || !owner.IsWellKnown(WellKnownSidType.LocalSystemSid)) return;
                pipe.Write(message);
                pipe.WaitForPipeDrain();
            }
            catch (Exception e) when (e is TimeoutException or IOException or UnauthorizedAccessException)
            {
                // not installed, or restarting: the key is lost, as it was before
            }
        }
    }

    [DllImport("user32.dll", SetLastError = true)] static extern nint OpenInputDesktop(uint flags, bool inherit, uint access);
    [DllImport("user32.dll")] static extern bool CloseDesktop(nint desktop);
}
