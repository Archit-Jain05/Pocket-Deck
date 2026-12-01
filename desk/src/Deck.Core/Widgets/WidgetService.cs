namespace Deck.Core;

/// Serves the widget pages: reads a widget's data only while some phone is
/// showing it, sends it when it changes, and ticks To Do tasks.
public sealed class WidgetService(IWidgetSources source, Func<IConnection, bool> isOpen, TimeProvider clock)
{
    static readonly TimeSpan Poll = TimeSpan.FromSeconds(2);        // as often as PulseTemps publishes
    static readonly TimeSpan CswapEvery = TimeSpan.FromMinutes(1);  // as the desktop widget
    static readonly TimeSpan FlushEvery = TimeSpan.FromSeconds(5);  // as the desktop widget

    readonly Lock _gate = new();
    /// Per phone: the widgets it is showing, each with the line last sent.
    readonly Dictionary<IConnection, Dictionary<string, string?>> _watching = [];
    readonly SemaphoreSlim _wake = new(0);
    readonly SemaphoreSlim _act = new(1, 1);        // one PulseAct at a time
    readonly SemaphoreSlim _command = new(1, 1);    // one tick at a time
    readonly TodoModel _todo = new(source, clock);
    readonly BatteryList _batteries = new();

    AiLimits? _ai;
    IReadOnlyList<ClaudeDir>? _folders;
    DateTimeOffset _foldersAt;
    DateTimeOffset _aiAt, _flushedAt;
    bool _fetching;
    string? _completedFor;

    public bool Watched { get { lock (_gate) return _watching.Count > 0; } }

    public async Task OnCommandAsync(IConnection from, WidgetMsg m)
    {
        switch (m)
        {
            case WidgetSub { Widget: "ai" or "batteries" or "todo" or "claude" } s:
                lock (_gate)
                {
                    if (!_watching.TryGetValue(from, out var widgets)) _watching[from] = widgets = [];
                    if (s.On) widgets[s.Widget] = null;
                    else widgets.Remove(s.Widget);
                    if (widgets.Count == 0) _watching.Remove(from);
                }
                _wake.Release();
                break;

            case ClaudeStart s:
                if (Folders().FirstOrDefault(p => p.Id == s.Id) is not { } project)
                    await from.SendAsync(new Error("That project isn't on the laptop's list any more."));
                else if (source.StartClaude(project.Path, s.Resume) is { } problem)
                    await from.SendAsync(new Error(problem));
                break;

            case ClaudeSwitch w:
                await _command.WaitAsync();
                try { await SwitchAsync(from, w.Number); }
                finally { _command.Release(); }
                break;

            case TodoTick t:
                await _command.WaitAsync();
                try { await TickTaskAsync(from, t); }
                finally { _command.Release(); }
                break;
        }
    }

    /// The phone may only name an account the laptop listed.
    async Task SwitchAsync(IConnection from, int number)
    {
        if (_ai?.Accounts.FirstOrDefault(a => a.Number == number) is not { } account)
        {
            await from.SendAsync(new Error("That account isn't on the laptop's list any more."));
            return;
        }
        if (account.Active) return;
        if (!await source.CswapSwitchAsync(number))
        {
            await from.SendAsync(new Error("cswap couldn't switch accounts."));
            return;
        }
        _aiAt = default; // read the accounts again now
        _wake.Release();
    }

    /// The project folders, looked up at most every 30 s (it reads session files).
    IReadOnlyList<ClaudeDir> Folders()
    {
        lock (_gate)
        {
            if (_folders is null || clock.GetUtcNow() - _foldersAt >= TimeSpan.FromSeconds(30))
            {
                var (pinned, recent) = source.ClaudeFolders();
                _folders = ClaudeProjects.Build(pinned, recent);
                _foldersAt = clock.GetUtcNow();
            }
            return _folders;
        }
    }

    /// The phone may only name a task the laptop lists.
    async Task TickTaskAsync(IConnection from, TodoTick tick)
    {
        var task = _todo.Read().Tasks.FirstOrDefault(t => t.Id == tick.Id);
        if (task is null)
        {
            await from.SendAsync(new Error("That task isn't on the laptop's list any more."));
            return;
        }
        if (task.Done == tick.Done) return; // tapped twice
        if (tick.Done && task.Repeating)
        {
            // Completing one in To Do also creates its next occurrence, so the widget never writes these.
            await from.SendAsync(new Error("Repeating tasks can only be ticked off in To Do on the laptop."));
            return;
        }
        // 0: saved. 2: queued until To Do closes.
        if (await ActAsync(tick.Done ? "todo-done" : "todo-undone", task.Id!) is not (0 or 2))
        {
            await from.SendAsync(new Error("Couldn't save that in To Do."));
            return;
        }
        _todo.Mark(task.Id!, tick.Done);
        _wake.Release();
    }

    async Task<int> ActAsync(params string[] args)
    {
        await _act.WaitAsync();
        try { return await source.ActAsync(args); }
        finally { _act.Release(); }
    }

    /// One round: read what is being watched and send what changed. Not to be run twice at once.
    public async Task TickAsync()
    {
        string[] wanted;
        lock (_gate)
        {
            foreach (var gone in _watching.Keys.Where(c => !isOpen(c)).ToList()) _watching.Remove(gone);
            wanted = [.. _watching.Values.SelectMany(w => w.Keys).Distinct()];
        }

        if (wanted.Contains("ai"))
        {
            if (!_fetching && clock.GetUtcNow() - _aiAt >= CswapEvery) _ = FetchAiAsync(); // slow: doesn't hold the others up
            if (_ai is { } ai) await SendAsync("ai", ai);
        }
        if (wanted.Contains("claude")) await SendAsync("claude", new ClaudeState([.. Folders().Select(f => new ClaudeProject(f.Id, f.Name))]));
        if (wanted.Contains("batteries")) await SendAsync("batteries", _batteries.Read(source));
        if (wanted.Contains("todo"))
        {
            await MaintainToDoAsync();
            await SendAsync("todo", _todo.Read());
        }
    }

    async Task FetchAiAsync()
    {
        _fetching = true;
        _aiAt = clock.GetUtcNow();
        try { _ai = AiLimitsParser.Parse(await source.CswapAsync()); }
        catch (Exception) { _ai = new AiLimits(false, []); }
        finally { _fetching = false; }
        _wake.Release();
    }

    /// The widget's two chores: publish the completed tasks when the data
    /// changes, and keep trying to save what waits for To Do to close.
    async Task MaintainToDoAsync()
    {
        if (!source.CanAct) return;
        if (source.Read("ToDoSynced") is { } synced && synced != _completedFor)
        {
            _completedFor = synced;
            await ActAsync("todo-completed");
        }
        if (_todo.Pending() > 0 && clock.GetUtcNow() - _flushedAt >= FlushEvery)
        {
            _flushedAt = clock.GetUtcNow();
            await ActAsync("todo-flush");
        }
    }

    async Task SendAsync(string widget, Msg m)
    {
        var line = Protocol.Serialize(m);
        List<IConnection> due = [];
        lock (_gate)
        {
            foreach (var (c, widgets) in _watching)
            {
                if (!widgets.TryGetValue(widget, out var last) || last == line) continue;
                widgets[widget] = line;
                due.Add(c);
            }
        }
        foreach (var c in due)
        {
            try { await c.SendAsync(m); }
            catch (Exception)
            {
                lock (_gate) _watching.Remove(c);
            }
        }
    }

    /// Sleeps until a phone looks; while one does, a round every 2 s.
    public async Task RunAsync(CancellationToken ct)
    {
        while (!ct.IsCancellationRequested)
        {
            try { await TickAsync(); }
            catch (Exception)
            {
                // one bad round (a registry value changing mid-read) must not stop the pages
            }
            await _wake.WaitAsync(Watched ? Poll : Timeout.InfiniteTimeSpan, ct);
            while (_wake.Wait(0)) { } // several nudges, one round
        }
    }
}
