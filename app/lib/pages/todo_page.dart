import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';
import 'widget_watch.dart';

const _repeatingNote = 'Repeating tasks can only be ticked off in To Do on the laptop.';
const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Today", "Tomorrow", a weekday within the week, else "12 Nov"; and its
/// colour: red overdue, blue today.
(String, Color)? dueLabel(String? due, DateTime now) {
  final d = due == null ? null : DateTime.tryParse(due);
  if (d == null) return null;
  final days = DateTime.utc(d.year, d.month, d.day).difference(DateTime.utc(now.year, now.month, now.day)).inDays;
  final text = switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    > 1 && < 7 => _days[d.weekday - 1],
    _ => '${d.day} ${_months[d.month - 1]}',
  };
  return (text, days < 0 ? C.error : (days == 0 ? C.accent : C.muted));
}

/// Microsoft To Do, as the desktop widget shows it: the lists on the left, the
/// picked list's tasks on the right (they scroll). The circle ticks a task off
/// or reopens it. Nothing is added or deleted from here.
class TodoPage extends StatefulWidget {
  const TodoPage({super.key, required this.session, this.now = DateTime.now});
  final Session session;
  final DateTime Function() now;

  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  Session get session => widget.session;

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _onError() {
    if (session.widgets.error.value case final e?) _say(e.message);
  }

  @override
  void initState() {
    super.initState();
    session.widgets.error.addListener(_onError);
  }

  @override
  void dispose() {
    session.widgets.error.removeListener(_onError);
    super.dispose();
  }

  void _tick(TodoTask task) {
    buzz();
    if (task.repeating && !task.done) {
      _say(_repeatingNote);
    } else {
      session.send(TodoTick(task.id!, !task.done));
    }
  }

  @override
  Widget build(BuildContext context) => WidgetWatch(
        session: session,
        kind: 'todo',
        child: ListenableBuilder(
          listenable: Listenable.merge([session.widgets.todo, session.widgets.todoList]),
          builder: (context, _) {
            final todo = session.widgets.todo.value;
            if (todo == null) return const EmptyNote('Waiting for the laptop…');
            if (!todo.pulse) return const EmptyNote("Pulse isn't set up on the laptop, so there's no To Do here.");
            if (todo.lists.isEmpty) return const EmptyNote('No lists in To Do');
            // The picked list while it exists, else the default one.
            final picked = session.widgets.todoList.value;
            final list = todo.lists.where((l) => l.id == picked).firstOrNull ?? todo.lists.where((l) => l.isDefault).firstOrNull ?? todo.lists.first;
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
                SizedBox(width: 216, child: _lists(context, todo, list)),
                Expanded(child: _tasks(context, todo.tasks.where((t) => t.list == list.id).toList())),
              ]),
            );
          },
        ),
      );

  Widget _lists(BuildContext context, TodoState todo, TodoList shown) {
    final t = Theme.of(context).textTheme;
    return Glass(
      child: Material(
        type: MaterialType.transparency,
        child: Column(children: [
          Expanded(
            child: ListView(padding: const EdgeInsets.all(8), children: [
              for (final l in todo.lists)
                ListTile(
                  selected: l.id == shown.id,
                  selectedTileColor: C.edge.withValues(alpha: 0.48),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                  title: Text(l.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: Text('${todo.tasks.where((x) => x.list == l.id && !x.done).length}', style: t.labelLarge!.copyWith(color: C.muted, fontFeatures: tnum)),
                  onTap: () {
                    buzz();
                    session.widgets.todoList.value = l.id;
                  },
                ),
            ]),
          ),
          if (todo.pending > 0)
            Padding(
              padding: const EdgeInsets.all(8),
              child: Text('${todo.pending} to save', style: t.bodySmall!.copyWith(color: C.muted)),
            ),
        ]),
      ),
    );
  }

  Widget _tasks(BuildContext context, List<TodoTask> tasks) {
    final open = tasks.where((t) => !t.done).toList(), done = tasks.where((t) => t.done).toList();
    final rows = <Widget>[
      for (final task in open) _row(context, task),
      if (done.isNotEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text('${done.length} completed', style: Theme.of(context).textTheme.labelLarge!.copyWith(color: C.muted)),
        ),
      for (final task in done) _row(context, task),
    ];
    return Glass(
      child: Material(
        type: MaterialType.transparency,
        child: tasks.isEmpty
            ? const EmptyNote('Nothing to do')
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: rows.length,
                separatorBuilder: (_, _) => const Divider(height: 1, indent: 56, color: C.line),
                itemBuilder: (_, i) => rows[i],
              ),
      ),
    );
  }

  Widget _row(BuildContext context, TodoTask task) {
    final t = Theme.of(context).textTheme;
    final due = task.done ? null : dueLabel(task.due, widget.now());
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(spacing: 8, children: [
        IconButton(
          tooltip: task.id == null ? 'Waiting to be saved: ${task.title}' : '${task.done ? 'Reopen' : 'Tick off'} ${task.title}',
          icon: Icon(task.done ? LucideIcons.circleCheck : (task.id == null ? LucideIcons.circleDashed : LucideIcons.circle),
              size: 24, color: task.done ? C.accent : C.muted),
          onPressed: task.id == null ? null : () => _tick(task),
        ),
        Expanded(
          child: Text(
            task.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: task.done ? t.bodyLarge!.copyWith(color: C.muted, decoration: TextDecoration.lineThrough) : t.bodyLarge,
          ),
        ),
        if (task.repeating && !task.done) const Icon(LucideIcons.repeat, size: 16, color: C.muted, semanticLabel: 'Repeats'),
        if (task.important && !task.done) const Icon(LucideIcons.star, size: 16, color: C.compare, semanticLabel: 'Important'),
        if (due != null) Text(due.$1, style: t.bodySmall!.copyWith(color: due.$2, fontFeatures: tnum)),
        const SizedBox(width: 8),
      ]),
    );
  }
}
