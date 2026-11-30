using System.Globalization;

namespace Deck.Core;

/// The To Do widget's view: what PulseTemps and PulseAct publish in the
/// registry, merged the way the widget's ToDo.lua merges it.
public sealed class TodoModel(IWidgetSources source, TimeProvider clock)
{
    // Together these keep the `todo` message under the protocol's 1 MiB line.
    const int MaxTasks = 600, MaxTitle = 200;

    /// How long a tick made here is shown before the published data is believed again.
    static readonly TimeSpan Shown = TimeSpan.FromSeconds(10);

    readonly Lock _gate = new();
    readonly Dictionary<string, TodoTask> _known = []; // a queued tick leaves the open data: its title is remembered
    readonly Dictionary<string, (bool Done, DateTimeOffset At)> _marked = [];

    /// A tick (or un-tick) that PulseAct accepted.
    public void Mark(string id, bool done)
    {
        lock (_gate) _marked[id] = (done, clock.GetUtcNow());
    }

    /// How many ticks, new tasks and deletions wait for To Do to close.
    public int Pending() => Ids("ToDoPending").Count + Records("ToDoAdding", 3).Count + Ids("ToDoDeleting").Count + Ids("ToDoReopening").Count;

    public TodoState Read()
    {
        lock (_gate)
        {
            var rawLists = source.Read("ToDoLists");
            if (rawLists is null || !source.CanAct) return new TodoState(false, [], [], 0, null);
            var lists = Records("ToDoLists", 4).Select(f => new TodoList(f[0], Short(f[1]), f[3] == "1")).ToList();

            var data = Records("ToDo", 4).Where(f => f.Length > 4 && f[4].Length > 0)
                .Select(f => new TodoTask(f[4], f[1], Short(f[0]), f[2].Length == 0 ? null : f[2], f[3] == "1", f.Length > 5 && f[5] == "1", false))
                .ToList();
            var completed = Records("ToDoDone", 3).Select(f => new TodoTask(f[2], f[1], Short(f[0]), null, false, false, true)).ToList();
            foreach (var t in completed) _known.TryAdd(t.Id!, t);
            foreach (var t in data) _known[t.Id!] = t;

            var pending = Ids("ToDoPending");
            var reopening = Ids("ToDoReopening");
            var gone = Ids("ToDoDeleting");
            var now = clock.GetUtcNow();
            foreach (var id in _marked.Where(m => now - m.Value.At > Shown).Select(m => m.Key).ToList()) _marked.Remove(id);
            bool? State(string id) =>
                _marked.TryGetValue(id, out var m) ? m.Done : pending.Contains(id) ? true : reopening.Contains(id) ? false : null;

            var inData = data.Select(t => t.Id!).ToHashSet();

            // Reopened and not back in the open data yet: on top, and not tickable until they are.
            var open = _marked.Where(m => !m.Value.Done).OrderByDescending(m => m.Value.At).Select(m => m.Key)
                .Concat(reopening).Distinct()
                .Where(id => State(id) == false && !inData.Contains(id) && !gone.Contains(id) && _known.ContainsKey(id))
                .Select(id => _known[id] with { Id = null, Done = false })
                .ToList();
            // Added on the desktop and not saved yet (a saved task's id ends in the guid).
            open.AddRange(Records("ToDoAdding", 3)
                .Where(a => !data.Any(t => t.Id!.EndsWith(a[2], StringComparison.Ordinal)))
                .Select(a => new TodoTask(null, a[0], Short(a[1]), null, false, false, false)));
            open.AddRange(data.Where(t => State(t.Id!) != true && !gone.Contains(t.Id!)));

            var done = _marked.Where(m => m.Value.Done).OrderByDescending(m => m.Value.At).Select(m => m.Key)
                .Concat(pending)
                .Where(id => State(id) == true && _known.ContainsKey(id))
                .Concat(completed.Select(t => t.Id!).Where(id => State(id) != false && !inData.Contains(id)))
                .Distinct()
                .Where(id => !gone.Contains(id))
                .Select(id => _known[id] with { Done = true });

            long? synced = long.TryParse(source.Read("ToDoSynced"), NumberStyles.None, CultureInfo.InvariantCulture, out var s) && s > 0 ? s : null;
            return new TodoState(true, lists, [.. open.Concat(done).Take(MaxTasks)], Pending(), synced);
        }
    }

    // Records are split by \x1E, fields by \x1F.
    List<string[]> Records(string name, int fields) =>
        [.. (source.Read(name) ?? "").Split('\u001e').Select(r => r.Split('\u001f')).Where(f => f.Length >= fields)];

    List<string> Ids(string name) => [.. (source.Read(name) ?? "").Split('\u001e', StringSplitOptions.RemoveEmptyEntries)];

    static string Short(string title) =>
        title.Length <= MaxTitle ? title : title[..(char.IsHighSurrogate(title[MaxTitle - 1]) ? MaxTitle - 1 : MaxTitle)] + "…";
}
