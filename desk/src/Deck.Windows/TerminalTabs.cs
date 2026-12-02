using System.Collections.Concurrent;
using System.Windows.Automation;
using Deck.Core;

namespace Deck.Windows;

/// The tabs of Windows Terminal windows, read and picked through UI
/// Automation (the same way a screen reader does). A terminal's tabs are
/// only looked at every couple of seconds: it is a walk through another
/// program's window.
public sealed class WindowsTerminalTabs
{
    sealed record Seen(long At, IReadOnlyList<TabInfo> Tabs);

    static readonly TimeSpan Fresh = TimeSpan.FromSeconds(2), Patience = TimeSpan.FromSeconds(2);
    static readonly Condition IsTab = new PropertyCondition(AutomationElement.ControlTypeProperty, ControlType.TabItem);

    readonly ConcurrentDictionary<long, Seen> _seen = new();

    public static bool Applies(WinItem window) => string.Equals(window.Exe, "WindowsTerminal.exe", StringComparison.OrdinalIgnoreCase);

    /// The window's tabs in order; none if they can't be read (the last reading is kept meanwhile).
    public IReadOnlyList<TabInfo> Of(long hwnd)
    {
        var now = Environment.TickCount64;
        if (_seen.TryGetValue(hwnd, out var seen) && now - seen.At < Fresh.TotalMilliseconds) return seen.Tabs;
        var read = Run<IReadOnlyList<TabInfo>>(() => [.. Tabs(hwnd).Select(t => new TabInfo(t.Current.Name, Selected(t)))]);
        var tabs = read ?? seen?.Tabs ?? [];
        _seen[hwnd] = new Seen(now, tabs);
        return tabs;
    }

    /// Makes tab [index] the one showing. False if it isn't there.
    public bool Select(long hwnd, int index) => Act(hwnd, index, tab =>
    {
        ((SelectionItemPattern)tab.GetCurrentPattern(SelectionItemPattern.Pattern)).Select();
        return true;
    });

    /// Presses the tab's own close button. False if it isn't there.
    public bool Close(long hwnd, int index) => Act(hwnd, index, tab =>
    {
        var button = tab.FindFirst(TreeScope.Descendants, new PropertyCondition(AutomationElement.AutomationIdProperty, "CloseButton"));
        if (button is null) return false;
        ((InvokePattern)button.GetCurrentPattern(InvokePattern.Pattern)).Invoke();
        return true;
    });

    bool Act(long hwnd, int index, Func<AutomationElement, bool> what)
    {
        var done = Run(() => Tabs(hwnd) is var tabs && index >= 0 && index < tabs.Count && what(tabs[index]), false);
        _seen.TryRemove(hwnd, out _); // what the window shows has changed
        return done;
    }

    static List<AutomationElement> Tabs(long hwnd) =>
        [.. AutomationElement.FromHandle((nint)hwnd).FindAll(TreeScope.Descendants, IsTab).Cast<AutomationElement>()];

    static bool Selected(AutomationElement tab) =>
        tab.TryGetCurrentPattern(SelectionItemPattern.Pattern, out var p) && ((SelectionItemPattern)p).Current.IsSelected;

    /// A terminal that is busy or hung must not hold up the window list.
    static T? Run<T>(Func<T> work, T? otherwise = default)
    {
        try
        {
            var task = Task.Run(work);
            return task.Wait(Patience) ? task.Result : otherwise;
        }
        catch (Exception)
        {
            return otherwise; // the window went away mid-read
        }
    }
}
