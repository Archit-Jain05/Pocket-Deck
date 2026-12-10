namespace Deck.Core;

/// Serves the widget pages: reads a widget's data only while some phone is
/// showing it, sends it when it changes, and ticks To Do tasks.
public sealed class WidgetService(IWidgetSources source, Func<IConnection, bool> isOpen, TimeProvider clock)
{
    static readonly TimeSpan Poll = TimeSpan.FromSeconds(2);        // as often as PulseTemps publishes
    static readonly TimeSpan CswapEvery = TimeSpan.FromMinutes(1);  // as the desktop widget
    static readonly TimeSpan GitHubEvery = TimeSpan.FromMinutes(10);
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
    GitHubState? _git;
    IReadOnlyDictionary<string, string> _pages = new Dictionary<string, string>(); // repository id → its address
    DateTimeOffset _gitAt;
    bool _gitFetching;
    IReadOnlyList<ClaudeSession>? _sessions;
    DateTimeOffset _sessionsAt;
    DateTimeOffset _aiAt, _flushedAt;
    bool _fetching;
    string? _completedFor;

    public bool Watched { get { lock (_gate) return _watching.Count > 0; } }

    public async Task OnCommandAsync(IConnection from, WidgetMsg m)
    {
        switch (m)
        {
            case WidgetSub { Widget: "ai" or "batteries" or "todo" or "claude" or "github" } s:
                lock (_gate)
                {
                    if (!_watching.TryGetValue(from, out var widgets)) _watching[from] = widgets = [];
                    if (s.On) widgets[s.Widget] = null;
                    else widgets.Remove(s.Widget);
                    if (widgets.Count == 0) _watching.Remove(from);
                    if (s is { Widget: "claude", On: true }) _sessions = null; // newly opened: order by recent use
                }
                _wake.Release();
                break;

            case ClaudeStart { Id: "" }: // the phone's New session tile: where you last worked, else your home folder
                if (source.StartClaude(Sessions().FirstOrDefault()?.Folder ?? Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), null) is { } trouble)
                    await from.SendAsync(new Error(trouble));
                break;

            case ClaudeStart s:
                if (Sessions().FirstOrDefault(c => c.Id == s.Id) is not { } chat)
                    await from.SendAsync(new Error("That session isn't on the laptop's list any more."));
                else if (source.StartClaude(chat.Folder, s.Resume ? chat.Id : null) is { } problem)
                    await from.SendAsync(new Error(problem));
                break;

            case ClaudeDelete d:
                if (Sessions().FirstOrDefault(c => c.Id == d.Id) is not { } doomed)
                    await from.SendAsync(new Error("That session isn't on the laptop's list any more."));
                else if (source.DeleteClaude(doomed.Id) is { } failure)
                    await from.SendAsync(new Error(failure));
                else
                {
                    lock (_gate) _sessions = null; // gone from every watching phone
                    _wake.Release();
                }
                break;

            case RepoOpen r:
                if (!_pages.TryGetValue(r.Id, out var page))
                    await from.SendAsync(new Error("That repository isn't on the laptop's list any more."));
                else
                    try { source.OpenPage(page); }
                    catch (Exception) { await from.SendAsync(new Error("The laptop couldn't open the browser.")); }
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

    /// The sessions, looked up at most every 30 s (it reads their files). While
    /// the page stays open they keep their places; new ones come in at the front.
    IReadOnlyList<ClaudeSession> Sessions()
    {
        lock (_gate)
        {
            if (_sessions is null || clock.GetUtcNow() - _sessionsAt >= TimeSpan.FromSeconds(30))
            {
                var places = _sessions?.Select((s, i) => (s.Id, i)).ToDictionary(p => p.Id, p => p.i);
                var now = source.ClaudeSessions();
                _sessions = places is null ? now : [.. now.OrderBy(s => places.GetValueOrDefault(s.Id, -1))];
                _sessionsAt = clock.GetUtcNow();
            }
            return _sessions;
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
        if (wanted.Contains("github"))
        {
            // A failure is tried again after a minute; a good answer lasts ten.
            var lasts = _git is { Available: true } ? GitHubEvery : CswapEvery;
            if (!_gitFetching && (_git is null || clock.GetUtcNow() - _gitAt >= lasts)) _ = FetchGitHubAsync(); // slow: doesn't hold the others up
            if (_git is { } git) await SendAsync("github", git);
        }
        if (wanted.Contains("claude")) await SendAsync("claude", new ClaudeState([.. Sessions().Select(s => new ClaudeEntry(s.Id, s.Name))]));
        if (wanted.Contains("batteries")) await SendAsync("batteries", _batteries.Read(source));
        if (wanted.Contains("todo"))
        {
            await MaintainToDoAsync();
            await SendAsync("todo", _todo.Read());
        }
    }

    async Task FetchGitHubAsync()
    {
        _gitFetching = true;
        _gitAt = clock.GetUtcNow();
        try
        {
            var (state, pages) = GitHubParser.Parse(await source.GitHubAsync());
            // A failed refresh keeps the last good answer on the page.
            if (state.Available || _git is not { Available: true }) (_git, _pages) = (state, pages);
        }
        catch (Exception) { _git ??= GitHubParser.Nothing; }
        finally { _gitFetching = false; }
        _wake.Release();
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
