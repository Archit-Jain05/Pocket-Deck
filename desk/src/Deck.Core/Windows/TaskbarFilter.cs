namespace Deck.Core;

public sealed record WindowFacts(long Hwnd, string Title, bool Visible, bool Cloaked, bool ToolWindow, bool AppWindow, bool HasOwner);

public static class TaskbarFilter
{
    /// The taskbar's own rule: visible, not cloaked, titled, not a tool
    /// window, and either unowned or marked APPWINDOW.
    public static bool IsTaskbarWindow(WindowFacts f) =>
        f.Visible && !f.Cloaked && f.Title.Length > 0 && !f.ToolWindow && (!f.HasOwner || f.AppWindow);
}
