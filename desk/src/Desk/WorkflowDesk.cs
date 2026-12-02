using Deck.Core;
using Deck.Windows;

namespace Desk;

/// Workflow steps on the real laptop.
sealed class WorkflowDesk(WindowEnumerator windows, WindowCommands windowCommands, IconCache icons) : IWorkflowDesk
{
    public IReadOnlyList<WinItem> Windows() => windows.List();
    public void Start(AppEntry app, bool maximised) => Launcher.Start(app, maximised);
    public (string? Exe, string? AppId) Identity(AppEntry app) => Launcher.Identity(app);
    public string? AppIdOf(long hwnd) => icons.AppIdOf(hwnd);
    public void Apply(long hwnd, string op, IReadOnlyList<WinItem> list) => windowCommands.Apply(hwnd, op, null, list);
    public void Press(IReadOnlyList<ushort> keys) => Input.Press(keys);
    public void Media(string op) => Input.Media(op);
    public void Run(DeskCommand command) => Launcher.Run(command.Path, command.Args);
    public Task Delay(TimeSpan time) => Task.Delay(time);
}
