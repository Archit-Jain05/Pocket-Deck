namespace Deck.Core;

/// What a workflow can do to the laptop.
public interface IWorkflowDesk
{
    IReadOnlyList<WinItem> Windows();
    void Start(AppEntry app, bool maximised);
    (string? Exe, string? AppId) Identity(AppEntry app);
    string? AppIdOf(long hwnd);
    void Apply(long hwnd, string op, IReadOnlyList<WinItem> list);
    void Press(IReadOnlyList<ushort> keys);
    void Media(string op);
    void Run(DeskCommand command);
    Task Delay(TimeSpan time);
}

/// Runs a phone's workflow. Every step must name something the laptop already
/// allows (a listed app, a snap, a key combo, a media key, a command from
/// settings.json); otherwise none of them run.
/// [commands] returns null when settings.json can't be read.
public sealed class WorkflowRunner(IWorkflowDesk desk, Func<IReadOnlyList<AppEntry>> apps, Func<IReadOnlyList<DeskCommand>?> commands)
{
    public const int MaxSteps = 16;

    // ponytail: a fixed pause so one step lands before the next; make it a step kind if some app needs longer.
    static readonly TimeSpan Between = TimeSpan.FromMilliseconds(300);
    static readonly TimeSpan Tick = TimeSpan.FromMilliseconds(250);

    sealed record Step(string Failure, Func<IConnection, Task> Do);

    int _running;

    public async Task SendCommandsAsync(IConnection to)
    {
        var all = commands();
        if (all is null) await to.SendAsync(new Error("Desk's settings.json isn't valid, so its commands can't be read."));
        await to.SendAsync(new Commands([.. (all ?? []).Select(c => new CommandItem(CommandList.Id(c.Name), c.Name))]));
    }

    /// Never throws: it runs without being awaited, and tells [from] what went wrong.
    public async Task RunAsync(IConnection from, IReadOnlyList<WorkflowStep> steps)
    {
        try
        {
            if (Interlocked.CompareExchange(ref _running, 1, 0) != 0)
            {
                await from.SendAsync(new Error("A workflow is already running."));
                return;
            }
            try { await RunStepsAsync(from, steps); }
            finally { Volatile.Write(ref _running, 0); }
        }
        catch (Exception)
        {
            // the phone went away, or the laptop's lists couldn't be read
        }
    }

    async Task RunStepsAsync(IConnection from, IReadOnlyList<WorkflowStep> steps)
    {
        if (steps.Count is 0 or > MaxSteps)
        {
            await from.SendAsync(new Error($"A workflow has 1 to {MaxSteps} steps."));
            return;
        }
        var ready = new List<Step>();
        foreach (var step in steps)
        {
            if (Resolve(step) is not { } resolved)
            {
                await from.SendAsync(new Error($"Nothing was run: step {ready.Count + 1} isn't available on the laptop."));
                return;
            }
            ready.Add(resolved);
        }
        foreach (var (i, step) in ready.Index())
        {
            if (i > 0) await desk.Delay(Between);
            try { await step.Do(from); }
            catch (Exception)
            {
                await from.SendAsync(new Error(step.Failure));
                return;
            }
        }
    }

    /// Null if the step names anything the laptop doesn't allow.
    Step? Resolve(WorkflowStep? s)
    {
        switch (s?.Kind)
        {
            case "app" when AppCatalog.Find(apps(), s.Value) is { } app && (s.Snap is null || SnapLayout.IsSnap(s.Snap)):
                return new($"Couldn't open {app.Name}.", from => OpenAsync(from, app, s.Snap));
            case "keys":
                try
                {
                    var keys = KeyCombo.Parse(s.Value);
                    return Now("Couldn't press that shortcut.", () => desk.Press(keys));
                }
                catch (FormatException) { return null; }
            case "media" when s.Value is "playpause" or "next" or "prev" or "stop":
                return Now("Couldn't press that media key.", () => desk.Media(s.Value));
            case "command" when commands() is { } all && CommandList.Find(all, s.Value) is { } command:
                return Now($"Couldn't run {command.Name}.", () => desk.Run(command));
            default:
                return null;
        }
    }

    static Step Now(string failure, Action act) => new(failure, _ => { act(); return Task.CompletedTask; });

    /// Opens the app and, for up to 10 s, waits for its window, to snap it (or
    /// maximise it, as a pinned tap does). An app that was already open and
    /// brings up no new window is moved where it is, after 3 s.
    async Task OpenAsync(IConnection from, AppEntry app, string? snap)
    {
        var op = snap ?? (LaunchMatch.ShouldMaximise(app.Path) ? "maximise" : null);
        var before = desk.Windows().Select(w => w.Hwnd).ToHashSet();
        desk.Start(app, op == "maximise");
        if (op is null) return;
        var (exe, appId) = desk.Identity(app);
        // Guessing waits out splash screens (3 s), or just 1 s when there's nothing to wait for.
        var guessAfter = exe is null && appId is null ? 4 : 12;
        for (var tick = 1; tick <= 40; tick++)
        {
            await desk.Delay(Tick);
            var list = desk.Windows();
            var fresh = list.Where(w => !before.Contains(w.Hwnd)).ToList();
            var window = LaunchMatch.Pick(exe, appId, fresh, desk.AppIdOf, mayGuess: tick >= guessAfter);
            if (window is null && fresh.Count == 0 && tick >= 12)
                window = LaunchMatch.Pick(exe, appId, list, desk.AppIdOf, mayGuess: false);
            if (window is null) continue;
            desk.Apply(window.Hwnd, op, list);
            return;
        }
        if (snap is not null) await from.SendAsync(new Error($"Couldn't find {app.Name}'s window to snap it."));
    }
}
