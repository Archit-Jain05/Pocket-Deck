import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../edit/pick_apps.dart';
import '../layout.dart';
import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';

/// Ten spots for apps picked from the laptop's list. A tap opens an app; an
/// empty spot is a dotted placeholder that pins an app right there; a long
/// press changes or removes an app, leaving the others where they are.
/// While [editing] (the title bar's pencil), apps show a × to remove them and
/// a tap swaps them.
class PinnedPage extends StatefulWidget {
  const PinnedPage({super.key, required this.session, required this.page, required this.onChanged, this.editing});
  final Session session;
  final DeckPage page;
  final ValueChanged<DeckPage> onChanged;
  final ValueListenable<bool>? editing;

  @override
  State<PinnedPage> createState() => _PinnedPageState();
}

class _PinnedPageState extends State<PinnedPage> {
  static final _notEditing = ValueNotifier(false);

  @override
  void initState() {
    super.initState();
    if (widget.session.apps.value.isEmpty) widget.session.send(const AppsGet());
  }

  /// The page's ten spots: its tiles, then empties.
  List<Tile> get _spots => [
        ...widget.page.tiles.take(DeckGrid.slots),
        for (var i = widget.page.tiles.length; i < DeckGrid.slots; i++) const EmptyTile(),
      ];

  void _set(int spot, Tile tile) => _save(_spots..[spot] = tile);

  /// Editing: an app dropped on another swaps with it; on an empty spot, moves there.
  void _move(int from, int to) {
    final spots = _spots;
    final moving = spots[from];
    spots[from] = spots[to];
    spots[to] = moving;
    _save(spots);
  }

  void _save(List<Tile> spots) {
    // Saved without the empties at the end; the ones in between hold places.
    while (spots.isNotEmpty && spots.last is EmptyTile) {
      spots.removeLast();
    }
    setState(() => widget.page.tiles = spots);
    widget.onChanged(widget.page);
  }

  Future<void> _pin(int spot) async {
    final app = await pickApp(context, widget.session);
    if (app != null && mounted) _set(spot, AppTile(app.id, app.name));
  }

  Future<void> _manage(int spot, String name) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(name, style: const TextStyle(color: C.muted))),
          ListTile(leading: const Icon(LucideIcons.replace), title: const Text('Change app'), onTap: () => Navigator.pop(context, 'change')),
          ListTile(leading: const Icon(LucideIcons.trash2, color: C.error), title: const Text('Remove'), onTap: () => Navigator.pop(context, 'remove')),
        ]),
      ),
    );
    if (!mounted) return;
    if (action == 'change') await _pin(spot);
    if (action == 'remove') _set(spot, const EmptyTile());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([widget.session.apps, widget.editing ?? _notEditing, widget.session.store.showAppLabels]),
        builder: (context, _) {
          final apps = widget.session.apps.value;
          final showLabels = widget.session.store.showAppLabels.value;
          final editing = (widget.editing ?? _notEditing).value;
          final byId = {for (final a in apps) a.id: a};
          Widget app(int spot, String appId, String label, Widget icon, {bool known = true, bool dim = false}) => DeckTile(
                key: ValueKey('$spot:$appId'),
                icon: icon,
                label: label,
                dim: dim,
                // Editing: a tap swaps the app. Otherwise it opens (if the laptop has it).
                onTap: editing ? () => _pin(spot) : (known ? () => widget.session.send(Launch(appId)) : null),
                onLongPress: () => _manage(spot, label),
                onClose: editing ? () => _set(spot, const EmptyTile()) : null,
                closeTooltip: 'Remove $label',
                showLabel: showLabels,
              );
          // Editing: every spot takes a dropped app; apps can be picked up and dragged.
          Widget spotFor(int spot, Widget cell, {Widget? dragIcon}) => !editing
              ? cell
              : DragTarget<int>(
                  key: ValueKey('$spot:target'),
                  onWillAcceptWithDetails: (d) => d.data != spot,
                  onAcceptWithDetails: (d) => _move(d.data, spot),
                  builder: (context, over, _) => DecoratedBox(
                    position: DecorationPosition.foreground,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      border: over.isNotEmpty ? Border.all(color: C.accent, width: 2) : null,
                    ),
                    child: dragIcon == null
                        ? cell
                        : Draggable<int>(
                            data: spot,
                            childWhenDragging: Opacity(opacity: 0.3, child: cell),
                            feedback: Material(
                              type: MaterialType.transparency,
                              child: SizedBox.square(dimension: 88, child: Glass(child: Center(child: SizedBox.square(dimension: 48, child: Center(child: dragIcon))))),
                            ),
                            child: cell,
                          ),
                  ),
                );
          return DeckGrid(children: [
            for (final (spot, t) in _spots.indexed)
              switch (t) {
                AppTile(:final appId, :final name) => switch (byId[appId]) {
                    final a? => spotFor(spot, app(spot, appId, a.name, LaptopIcon(session: widget.session, iconKey: a.icon)),
                        dragIcon: LaptopIcon(session: widget.session, iconKey: a.icon)),
                    // Not listed yet: show it as pinned; the laptop checks the id.
                    null when apps.isEmpty => spotFor(spot, app(spot, appId, name, const Icon(LucideIcons.appWindow, size: 32, color: C.muted)),
                        dragIcon: const Icon(LucideIcons.appWindow, size: 32, color: C.muted)),
                    null => spotFor(spot, app(spot, appId, '$name · not on the laptop', const Icon(LucideIcons.circleSlash, size: 32, color: C.muted), known: false, dim: true),
                        dragIcon: const Icon(LucideIcons.circleSlash, size: 32, color: C.muted)),
                  },
                _ => spotFor(spot, EmptyCell(key: ValueKey('$spot:empty'), tooltip: 'Pin an app here', onTap: () => _pin(spot))),
              },
          ]);
        },
      );
}
