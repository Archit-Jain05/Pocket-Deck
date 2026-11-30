using System.ComponentModel;
using System.Diagnostics;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Text;
using Deck.Core;
using Microsoft.Win32.SafeHandles;

namespace Deck.Windows;

/// Runs a console program as the ordinary user, hidden, without a shell, and
/// reads what it prints. Desk runs elevated and these programs sit in folders
/// the user can write to, so they must never inherit that: the child is made a
/// child of Explorer, which gives it Explorer's unelevated token.
public static class UserProcess
{
    public sealed record Result(int Exit, string Output);

    /// Null if it couldn't be started or didn't finish in time.
    public static async Task<Result?> RunAsync(string exe, IReadOnlyList<string> args, TimeSpan timeout)
    {
        try
        {
            return Environment.IsPrivilegedProcess ? await RunUnderExplorerAsync(exe, args, timeout) : await RunAsSelfAsync(exe, args, timeout);
        }
        catch (Exception) { return null; }
    }

    static async Task<Result?> RunAsSelfAsync(string exe, IReadOnlyList<string> args, TimeSpan timeout)
    {
        var start = new ProcessStartInfo(exe) { UseShellExecute = false, CreateNoWindow = true, RedirectStandardOutput = true, StandardOutputEncoding = Encoding.UTF8 };
        foreach (var a in args) start.ArgumentList.Add(a);
        using var p = Process.Start(start)!;
        using var limit = new CancellationTokenSource(timeout);
        try
        {
            var text = p.StandardOutput.ReadToEndAsync(limit.Token);
            await p.WaitForExitAsync(limit.Token);
            return new Result(p.ExitCode, await text.WaitAsync(limit.Token));
        }
        catch (OperationCanceledException)
        {
            p.Kill(); // our own hung child
            return null;
        }
    }

    public static async Task<Result?> RunUnderExplorerAsync(string exe, IReadOnlyList<string> args, TimeSpan timeout)
    {
        using var pipe = new AnonymousPipeServerStream(PipeDirection.In, HandleInheritability.None);
        using var child = StartUnderExplorer(exe, args, pipe);
        using var reader = new StreamReader(pipe, Encoding.UTF8);
        var text = Task.Run(reader.ReadToEnd); // read as it runs, or a full pipe would stall it
        if (!await Task.Run(() => child.WaitOne(timeout)))
        {
            TerminateProcess(child.SafeWaitHandle, 1); // our own hung child
            return null;
        }
        if (!GetExitCodeProcess(child.SafeWaitHandle, out var exit)) throw new Win32Exception();
        return new Result((int)exit, await text.WaitAsync(timeout));
    }

    /// A process handle that can be waited on. Kept from CreateProcess, so a
    /// program that finishes at once can't slip away before we look.
    sealed class ChildProcess : WaitHandle
    {
        public ChildProcess(nint handle) => SafeWaitHandle = new SafeWaitHandle(handle, ownsHandle: true);
    }

    static ChildProcess StartUnderExplorer(string exe, IReadOnlyList<string> args, AnonymousPipeServerStream pipe)
    {
        GetWindowThreadProcessId(GetShellWindow(), out var shellPid);
        if (shellPid == 0) throw new InvalidOperationException("No shell to start it from.");
        using var shell = OpenProcess(ProcessCreateProcess | ProcessDupHandle, false, shellPid);
        if (shell.IsInvalid) throw new Win32Exception();
        using var self = Process.GetCurrentProcess();

        // The child inherits handles from its parent, so the pipe's writing end is lent to Explorer.
        if (!DuplicateHandle(self.SafeHandle.DangerousGetHandle(), pipe.ClientSafePipeHandle.DangerousGetHandle(),
                shell.DangerousGetHandle(), out var lent, 0, true, DuplicateSameAccess))
            throw new Win32Exception();

        nint size = 0, list = 0, values = 0;
        try
        {
            InitializeProcThreadAttributeList(0, 2, 0, ref size);
            list = Marshal.AllocHGlobal(size);
            if (!InitializeProcThreadAttributeList(list, 2, 0, ref size)) throw new Win32Exception();
            values = Marshal.AllocHGlobal(2 * nint.Size);
            Marshal.WriteIntPtr(values, shell.DangerousGetHandle());
            Marshal.WriteIntPtr(values, nint.Size, lent);
            if (!UpdateProcThreadAttribute(list, 0, AttributeParentProcess, values, nint.Size, 0, 0)
                || !UpdateProcThreadAttribute(list, 0, AttributeHandleList, values + nint.Size, nint.Size, 0, 0))
                throw new Win32Exception();

            var startup = new StartupInfoEx
            {
                Info = new StartupInfo { Cb = Marshal.SizeOf<StartupInfoEx>(), Flags = UseStdHandles, StdOutput = lent },
                AttributeList = list,
            };
            var line = (CommandLine.Build(exe, args) + '\0').ToCharArray();
            if (!CreateProcess(exe, line, 0, 0, true, ExtendedStartupInfo | CreateNoWindow, 0, null, ref startup, out var info))
                throw new Win32Exception();
            CloseHandle(info.Thread);
            return new ChildProcess(info.Process);
        }
        finally
        {
            // Take the lent handle back, or reading the pipe would never end.
            DuplicateHandle(shell.DangerousGetHandle(), lent, 0, out _, 0, false, DuplicateCloseSource);
            pipe.DisposeLocalCopyOfClientHandle();
            if (list != 0) { DeleteProcThreadAttributeList(list); Marshal.FreeHGlobal(list); }
            if (values != 0) Marshal.FreeHGlobal(values);
        }
    }

    const uint ProcessCreateProcess = 0x80, ProcessDupHandle = 0x40;
    const uint DuplicateCloseSource = 1, DuplicateSameAccess = 2;
    const nint AttributeParentProcess = 0x00020000, AttributeHandleList = 0x00020002;
    const int UseStdHandles = 0x100;
    const uint ExtendedStartupInfo = 0x00080000, CreateNoWindow = 0x08000000;

    [StructLayout(LayoutKind.Sequential)]
    struct StartupInfo
    {
        public int Cb;
        public nint Reserved, Desktop, Title;
        public int X, Y, XSize, YSize, XCountChars, YCountChars, FillAttribute, Flags;
        public short ShowWindow, Reserved2Size;
        public nint Reserved2, StdInput, StdOutput, StdError;
    }

    [StructLayout(LayoutKind.Sequential)]
    struct StartupInfoEx { public StartupInfo Info; public nint AttributeList; }

    [StructLayout(LayoutKind.Sequential)]
    struct ProcessInformation { public nint Process, Thread; public uint ProcessId, ThreadId; }

    [DllImport("user32.dll")] static extern nint GetShellWindow();
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(nint hwnd, out uint processId);
    [DllImport("kernel32.dll", SetLastError = true)] static extern SafeProcessHandle OpenProcess(uint access, bool inherit, uint processId);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool CloseHandle(nint handle);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool TerminateProcess(SafeWaitHandle process, uint exitCode);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GetExitCodeProcess(SafeWaitHandle process, out uint exitCode);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool DuplicateHandle(nint sourceProcess, nint source, nint targetProcess, out nint target, uint access, bool inherit, uint options);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool InitializeProcThreadAttributeList(nint list, int count, int flags, ref nint size);
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool UpdateProcThreadAttribute(nint list, uint flags, nint attribute, nint value, nint size, nint previous, nint returnSize);
    [DllImport("kernel32.dll")] static extern void DeleteProcThreadAttributeList(nint list);
    [DllImport("kernel32.dll", EntryPoint = "CreateProcessW", CharSet = CharSet.Unicode, SetLastError = true)]
    static extern bool CreateProcess(string application, [In, Out] char[] commandLine, nint processAttributes, nint threadAttributes,
        bool inheritHandles, uint flags, nint environment, string? directory, ref StartupInfoEx startup, out ProcessInformation info);
}
