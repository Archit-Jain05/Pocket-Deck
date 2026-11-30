import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../edit/workflow_editor.dart';
import '../layout.dart';
import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';

/// Ten spots for workflows. A tap runs one; an empty spot is a dotted
/// placeholder that builds one right there. Long-press to edit or remove.
class WorkflowsPage extends StatefulWidget {
  const WorkflowsPage({super.key, required this.session, required this.page, required this.onChanged});
  final Session session;
  final DeckPage page;
  final ValueChanged<DeckPage> onChanged;

  @override
  State<WorkflowsPage> createState() => _WorkflowsPageState();
}

class _WorkflowsPageState extends State<WorkflowsPage> {
  @override
  void initState() {
    super.initState();
    if (widget.session.apps.value.isEmpty) widget.session.send(const AppsGet());
    widget.session.send(const CommandsGet());
  }

  /// The page's ten spots: its tiles, then empties.
  List<Tile> _spots(DeckPage page) => [
        ...page.tiles.take(DeckGrid.slots),
        for (var i = page.tiles.length; i < DeckGrid.slots; i++) const EmptyTile(),
      ];

  Future<void> _edit(int spot, [WorkflowTile? old]) async {
    // Held on to: the game switch may swipe this page away while the editor is open.
    final page = widget.page, onChanged = widget.onChanged;
    final made = await editWorkflow(context, widget.session, old);
    if (made != null) _set(page, onChanged, spot, made);
  }

  void _set(DeckPage page, ValueChanged<DeckPage> onChanged, int spot, Tile tile) {
    final spots = _spots(page)..[spot] = tile;
    // Saved without the empties at the end; the ones in between hold places.
    while (spots.isNotEmpty && spots.last is EmptyTile) {
      spots.removeLast();
    }
    page.tiles = spots;
    if (mounted) setState(() {});
    onChanged(page);
  }

  Future<void> _manage(int spot, WorkflowTile tile) async {
    buzz();
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(LucideIcons.pencil), title: const Text('Edit'), onTap: () => Navigator.pop(context, 'edit')),
          ListTile(leading: const Icon(LucideIcons.trash2, color: C.error), title: const Text('Remove'), onTap: () => Navigator.pop(context, 'remove')),
        ]),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'edit':
        await _edit(spot, tile);
      case 'remove':
        _set(widget.page, widget.onChanged, spot, const EmptyTile());
    }
  }

  @override
  Widget build(BuildContext context) => DeckGrid(children: [
        for (final (spot, t) in _spots(widget.page).indexed)
          switch (t) {
            WorkflowTile(:final name, :final steps) => DeckTile(
                key: ValueKey('$spot:workflow'),
                icon: const Icon(LucideIcons.zap, size: 32, color: C.accent),
                label: name,
                onTap: () => widget.session.send(Workflow([for (final s in steps) s.step])),
                onLongPress: () => _manage(spot, t),
              ),
            _ => EmptyCell(key: ValueKey('$spot:empty'), tooltip: 'Add a workflow here', onTap: () => _edit(spot)),
          },
      ]);
}
