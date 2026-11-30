import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../layout.dart';
import '../look/look.dart';
import '../pages/snap_panel.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'add_tile.dart';
import 'pick_apps.dart';

/// The most steps the laptop runs (Deck.Core WorkflowRunner.MaxSteps).
const maxSteps = 16;

/// An app step's choices: no snap ('' here), then every snap the laptop knows.
final _snaps = <String, String>{
  '': 'Opens as usual',
  for (final zones in snapLayouts)
    for (final (op, label, _) in zones) op: label,
};

/// Builds or changes a workflow. Null if left without Save.
Future<WorkflowTile?> editWorkflow(BuildContext context, Session session, [WorkflowTile? tile]) =>
    Navigator.of(context).push<WorkflowTile>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _Editor(session: session, tile: tile)),
    );

/// A row of the list: its own identity, so it can be dragged.
class _Row {
  _Row(this.saved);
  SavedStep saved;
}

class _Editor extends StatefulWidget {
  const _Editor({required this.session, this.tile});
  final Session session;
  final WorkflowTile? tile;

  @override
  State<_Editor> createState() => _EditorState();
}

class _EditorState extends State<_Editor> {
  late final name = TextEditingController(text: widget.tile?.name);
  late final rows = [for (final s in widget.tile?.steps ?? const <SavedStep>[]) _Row(s)];

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  void _add(WorkflowStep step, String label) => setState(() => rows.add(_Row(SavedStep(step, label))));

  Future<void> _addApp() async {
    final app = await pickApp(context, widget.session, title: 'Open an app');
    if (app != null && mounted) _add(WorkflowStep('app', app.id), app.name);
  }

  Future<void> _addKey() async {
    switch (await addTile(context, step: true)) {
      case MediaTile(:final op) when mounted:
        _add(WorkflowStep('media', op), mediaOps[op] ?? op);
      case KeysTile(:final combo, :final label) when mounted:
        _add(WorkflowStep('keys', combo), label);
      default:
        break;
    }
  }

  Future<void> _addCommand() async {
    widget.session.send(const CommandsGet()); // fresh: settings.json may have changed
    final command = await showModalBottomSheet<CommandItem>(
      context: context,
      backgroundColor: C.surface,
      builder: (context) => SafeArea(
        child: ValueListenableBuilder(
          valueListenable: widget.session.commands,
          builder: (context, commands, _) => ListView(shrinkWrap: true, children: [
            if (commands.isEmpty)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Text('No commands yet. Add them to "Commands" in Desk’s settings.json on the laptop.', textAlign: TextAlign.center, style: TextStyle(color: C.muted)),
              ),
            for (final c in commands) ListTile(leading: const Icon(LucideIcons.terminal), title: Text(c.name), onTap: () => Navigator.pop(context, c)),
          ]),
        ),
      ),
    );
    if (command != null && mounted) _add(WorkflowStep('command', command.id), command.name);
  }

  void _save() {
    final typed = name.text.trim();
    Navigator.pop(context, WorkflowTile(typed.isEmpty ? rows.first.saved.label : typed, [for (final r in rows) r.saved]));
  }

  Widget _row(_Row row) {
    final SavedStep(:step, :label) = row.saved;
    return ListTile(
      key: ObjectKey(row),
      leading: Icon(
          switch (step.kind) {
            'app' => LucideIcons.appWindow,
            'keys' => LucideIcons.keyboard,
            'media' => mediaIcon(step.value),
            _ => LucideIcons.terminal,
          },
          color: C.accent),
      title: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
        if (step.kind == 'app')
          DropdownButton<String>(
            value: _snaps.containsKey(step.snap) ? step.snap : '',
            menuMaxHeight: 400,
            items: [for (final e in _snaps.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (snap) => setState(
                () => row.saved = SavedStep(WorkflowStep(step.kind, step.value, snap: snap == '' ? null : snap), label)),
          ),
        IconButton(tooltip: 'Remove $label', icon: const Icon(LucideIcons.x), onPressed: () => setState(() => rows.remove(row))),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final full = rows.length >= maxSteps;
    Widget adder(IconData icon, String label, VoidCallback onPressed) =>
        OutlinedButton.icon(icon: Icon(icon, size: 16), label: Text(label), onPressed: full ? null : onPressed);
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        backgroundColor: C.bg,
        title: Text(widget.tile == null ? 'New workflow' : 'Edit workflow'),
        actions: [TextButton(onPressed: rows.isEmpty ? null : _save, child: const Text('Save'))],
      ),
      body: ReorderableListView(
        padding: const EdgeInsets.only(bottom: 32),
        onReorderItem: (from, to) => setState(() => rows.insert(to, rows.removeAt(from))),
        header: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
            TextField(controller: name, decoration: const InputDecoration(labelText: 'Name (optional)')),
            Wrap(spacing: 8, runSpacing: 8, children: [
              adder(LucideIcons.appWindow, 'App', _addApp),
              adder(LucideIcons.keyboard, 'Keys or media', _addKey),
              adder(LucideIcons.terminal, 'Command', _addCommand),
            ]),
            Text(full ? 'That’s the most steps a workflow can have.' : 'Steps run from the top. Hold one to move it.',
                style: const TextStyle(color: C.muted)),
          ]),
        ),
        children: [for (final r in rows) _row(r)],
      ),
    );
  }
}
