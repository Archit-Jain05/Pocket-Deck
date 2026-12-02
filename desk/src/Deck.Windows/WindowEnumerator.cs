using Deck.Core;
using Windows.Win32;
using Windows.Win32.Foundation;
using Windows.Win32.Graphics.Dwm;
using Windows.Win32.System.Threading;
using Windows.Win32.UI.WindowsAndMessaging;

namespace Deck.Windows;

/// The windows the taskbar would show, top of the Z order first.
public sealed class WindowEnumerator(IconCache icons, WindowsTerminalTabs? tabs = null)
{
    Dictionary<uint, string> _exeByPid = [];

    public IReadOnlyList<WinItem> List()
    {
        var handles = new List<HWND>();
        PInvoke.EnumWindows((h, _) => { handles.Add(h); return true; }, default);
        var fg = PInvoke.GetForegroundWindow();
        var items = new List<WinItem>();
        var seen = new Dictionary<uint, string>();
        foreach (var h in handles)
        {
            if (!TaskbarFilter.IsTaskbarWindow(Facts(h))) continue;
            var path = ExePath(h, seen);
            var item = new WinItem(Handle(h), Title(h), Path.GetFileName(path), icons.KeyForWindow(Handle(h), path), h == fg, PInvoke.IsIconic(h));
            items.AddRange(tabs is not null && WindowsTerminalTabs.Applies(item) ? TerminalTabs.Expand(item, tabs.Of(item.Hwnd)) : [item]);
        }
        _exeByPid = seen;
        return items;
    }

    internal static unsafe long Handle(HWND h) => (nint)h.Value;

    static unsafe WindowFacts Facts(HWND h)
    {
        var ex = (WINDOW_EX_STYLE)(uint)PInvoke.GetWindowLong(h, WINDOW_LONG_PTR_INDEX.GWL_EXSTYLE);
        int cloaked = 0;
        _ = PInvoke.DwmGetWindowAttribute(h, DWMWINDOWATTRIBUTE.DWMWA_CLOAKED, &cloaked, sizeof(int));
        return new WindowFacts(
            Handle(h),
            Title(h),
            PInvoke.IsWindowVisible(h),
            cloaked != 0,
            ex.HasFlag(WINDOW_EX_STYLE.WS_EX_TOOLWINDOW),
            ex.HasFlag(WINDOW_EX_STYLE.WS_EX_APPWINDOW),
            !PInvoke.GetWindow(h, GET_WINDOW_CMD.GW_OWNER).IsNull);
    }

    static unsafe string Title(HWND h)
    {
        var len = PInvoke.GetWindowTextLength(h);
        if (len <= 0) return "";
        var buf = new char[len + 1];
        fixed (char* p = buf)
        {
            var n = PInvoke.GetWindowText(h, p, buf.Length);
            return new string(p, 0, n);
        }
    }

    unsafe string ExePath(HWND h, Dictionary<uint, string> seen)
    {
        uint pid = 0;
        _ = PInvoke.GetWindowThreadProcessId(h, &pid);
        if (seen.TryGetValue(pid, out var known) || _exeByPid.TryGetValue(pid, out known)) return seen[pid] = known;
        return seen[pid] = ProcessPath(pid);
    }

    public static unsafe uint ProcessId(long hwnd)
    {
        uint pid = 0;
        _ = PInvoke.GetWindowThreadProcessId(new HWND((nint)hwnd), &pid);
        return pid;
    }

    /// The full path of a process's exe, or "" if it can't be read.
    public static unsafe string ProcessPath(uint pid)
    {
        var process = PInvoke.OpenProcess(PROCESS_ACCESS_RIGHTS.PROCESS_QUERY_LIMITED_INFORMATION, false, pid);
        if (process.IsNull) return "";
        try
        {
            var buf = new char[1024];
            uint size = (uint)buf.Length;
            fixed (char* p = buf)
                return PInvoke.QueryFullProcessImageName(process, PROCESS_NAME_FORMAT.PROCESS_NAME_WIN32, p, &size) ? new string(p, 0, (int)size) : "";
        }
        finally
        {
            PInvoke.CloseHandle(process);
        }
    }
}
