// The lock screen helper. Windows' sign-in screen is on a desktop only SYSTEM may type into.
//   (no argument)  started by a task at boot as SYSTEM: keeps a "type" copy running in the screen's session.
//   type           in that session: takes key presses from Desk and types them, only while it is locked.
using System.ComponentModel;
using System.Diagnostics;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.AccessControl;
using System.Security.Principal;
using Deck.Core;

try
{
    if (args is ["type"]) Type();
    else Watch();
}
catch (Exception e)
{
    // Beside the exe: a folder only administrators can write, so SYSTEM can't be led elsewhere.
    File.AppendAllText(Path.Combine(AppContext.BaseDirectory, "keys.log"), $"{DateTime.Now:s} {string.Join(' ', args)}: {e}\n");
    Environment.Exit(1);
}

static void Type()
{
    var system = new SecurityIdentifier(WellKnownSidType.LocalSystemSid, null);
    var security = new PipeSecurity();
    // Desk runs elevated. An unelevated program's Administrators group is switched off, so it can't get in.
    security.AddAccessRule(new(new SecurityIdentifier(WellKnownSidType.NetworkSid, null), PipeAccessRights.FullControl, AccessControlType.Deny));
    security.AddAccessRule(new(system, PipeAccessRights.FullControl, AccessControlType.Allow));
    security.AddAccessRule(new(new SecurityIdentifier(WellKnownSidType.BuiltinAdministratorsSid, null), PipeAccessRights.ReadWrite, AccessControlType.Allow));
    security.SetOwner(system); // Desk checks this, so nothing else can stand in for the helper and collect a password

    using var pipe = NamedPipeServerStreamAcl.Create(SecureKeys.Pipe, PipeDirection.InOut, 1,
        PipeTransmissionMode.Byte, PipeOptions.FirstPipeInstance, 64, 64, security);
    nint desktop = 0;
    while (true)
    {
        pipe.WaitForConnection();
        if (SecureKeys.Read(pipe) is { } vks && Locked())
        {
            var now = Native.OpenInputDesktop(0, false, 0x10000000 /* GENERIC_ALL */);
            if (now != 0 && Native.SetThreadDesktop(now))
            {
                if (desktop != 0) Native.CloseDesktop(desktop);
                desktop = now;
                Press(vks);
            }
        }
        pipe.Disconnect();
    }
}

/// Only the locked screen: not the unlocked desktop, and not an administrator prompt.
static bool Locked()
{
    if (!Native.WTSQuerySessionInformation(0, -1, 25 /* WTSSessionInfoEx */, out var info, out _)) return false;
    var flags = Marshal.ReadInt32(info, 16); // SessionFlags: 0 is locked
    Native.WTSFreeMemory(info);
    return flags == 0;
}

static void Press(ushort[] vks)
{
    var inputs = new Native.Input[vks.Length * 2];
    for (var i = 0; i < vks.Length; i++)
    {
        inputs[i] = Key(vks[i], up: false);
        inputs[^(i + 1)] = Key(vks[i], up: true);
    }
    Native.SendInput((uint)inputs.Length, inputs, Marshal.SizeOf<Native.Input>());

    static Native.Input Key(ushort vk, bool up)
    {
        var extended = vk is >= 0x21 and <= 0x28 or 0x2D or 0x2E or 0x5B or 0x5D or 0x6F or 0x90;
        return new() { Type = 1, Vk = vk, Flags = (up ? 2u : 0) | (extended ? 1u : 0) };
    }
}

static void Watch()
{
    var exe = Environment.ProcessPath!;
    Process? child = null;
    uint session = 0;
    while (true)
    {
        var console = Native.WTSGetActiveConsoleSessionId();
        if (child is { HasExited: false } && console != session) child.Kill();
        if (console != 0xFFFFFFFF && (child is null || child.HasExited))
        {
            session = console;
            child = Start(exe, console);
        }
        Thread.Sleep(2000);
    }
}

/// A copy of this process's SYSTEM token, moved into the screen's session.
static Process Start(string exe, uint session)
{
    Check(Native.OpenProcessToken(Process.GetCurrentProcess().Handle, 0xF01FF, out var mine));
    Check(Native.DuplicateTokenEx(mine, 0xF01FF, 0, 2, 1 /* primary */, out var token));
    try
    {
        Check(Native.SetTokenInformation(token, 12 /* TokenSessionId */, ref session, 4));
        var si = new Native.StartupInfo { Size = Marshal.SizeOf<Native.StartupInfo>(), Desktop = @"winsta0\winlogon" };
        Check(Native.CreateProcessAsUser(token, exe, $"\"{exe}\" type", 0, 0, false, 0, 0, null, ref si, out var pi));
        var process = Process.GetProcessById((int)pi.ProcessId);
        Native.CloseHandle(pi.Process);
        Native.CloseHandle(pi.Thread);
        return process;
    }
    finally
    {
        Native.CloseHandle(token);
        Native.CloseHandle(mine);
    }

    static void Check(bool ok)
    {
        if (!ok) throw new Win32Exception(Marshal.GetLastWin32Error());
    }
}

static class Native
{
    [StructLayout(LayoutKind.Explicit, Size = 40)]
    public struct Input
    {
        [FieldOffset(0)] public uint Type;
        [FieldOffset(8)] public ushort Vk;
        [FieldOffset(12)] public uint Flags;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct StartupInfo
    {
        public int Size;
        public string? Reserved, Desktop, Title;
        public int X, Y, XSize, YSize, XChars, YChars, Fill, Flags;
        public short ShowWindow, Reserved2Size;
        public nint Reserved2, StdIn, StdOut, StdErr;
    }

    [StructLayout(LayoutKind.Sequential)]
    public struct ProcessInfo
    {
        public nint Process, Thread;
        public uint ProcessId, ThreadId;
    }

    [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint count, Input[] inputs, int size);
    [DllImport("user32.dll", SetLastError = true)] public static extern nint OpenInputDesktop(uint flags, bool inherit, uint access);
    [DllImport("user32.dll", SetLastError = true)] public static extern bool SetThreadDesktop(nint desktop);
    [DllImport("user32.dll")] public static extern bool CloseDesktop(nint desktop);
    [DllImport("kernel32.dll")] public static extern uint WTSGetActiveConsoleSessionId();
    [DllImport("kernel32.dll")] public static extern bool CloseHandle(nint handle);
    [DllImport("wtsapi32.dll", EntryPoint = "WTSQuerySessionInformationW", SetLastError = true)]
    public static extern bool WTSQuerySessionInformation(nint server, int session, int info, out nint buffer, out int bytes);
    [DllImport("wtsapi32.dll")] public static extern void WTSFreeMemory(nint buffer);
    [DllImport("advapi32.dll", SetLastError = true)] public static extern bool OpenProcessToken(nint process, uint access, out nint token);
    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern bool DuplicateTokenEx(nint token, uint access, nint attributes, int level, int type, out nint copy);
    [DllImport("advapi32.dll", SetLastError = true)]
    public static extern bool SetTokenInformation(nint token, int what, ref uint value, int size);
    [DllImport("advapi32.dll", EntryPoint = "CreateProcessAsUserW", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool CreateProcessAsUser(nint token, string app, string command, nint processSecurity, nint threadSecurity,
        bool inherit, uint flags, nint environment, string? directory, ref StartupInfo startup, out ProcessInfo info);
}
