import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../edit/pick_apps.dart';
import '../layout.dart';
import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';

/// Two pages of ten spots each (swipe sideways inside it to reach the second;
/// swiping on past either end carries on to the deck's next page) for apps
/// picked from the laptop's list. A tap opens an app; an
/// empty spot is a dotted placeholder that pins an app right there. A long
/// press on an app opens the edit mode. While
/// [editing] (the title bar's pencil): × removes an app (its spot stays
/// empty), a tap changes it, and long-press + drag moves it (onto another
/// app: they swap).
class PinnedPage extends StatefulWidget {
  const PinnedPage({super.key, required this.session, required this.page, required this.onChanged, this.editing, this.deck});
  final Session session;
  final DeckPage page;
  final ValueChanged<DeckPage> onChanged;
  final ValueNotifier<bool>? editing;

  /// The deck's pager, so a swipe past the last shortcut page carries on to its next page.
  final PageController? deck;

  @override
  State<PinnedPage> createState() => _PinnedPageState();
}

class _PinnedPageState extends State<PinnedPage> {
  static final _notEditing = ValueNotifier(false);
  static const _subs = 2; // pages of shortcuts
  static int get _total => DeckGrid.slots * _subs;
  final _sub = PageController();
  var _handOff = false; // a swipe is being passed on to the deck

  @override
  void initState() {
    super.initState();
    if (widget.session.apps.value.isEmpty) widget.session.send(const AppsGet());
  }

  @override
  void dispose() {
    _sub.dispose();
    super.dispose();
  }

  /// The page's twenty spots: its tiles, then empties.
  List<Tile> get _spots => [...widget.page.tiles.take(_total), for (var i = widget.page.tiles.length; i < _total; i++) const EmptyTile()];

  /// A swipe on the first shortcut page's left edge or the last one's right edge
  /// moves the deck's own pager, then settles it on a page when the finger lifts.
  bool _onScroll(ScrollNotification n) {
    final deck = widget.deck;
    if (n.depth != 0 || deck == null || !deck.hasClients || !deck.position.hasPixels) return false;
    if (n is OverscrollNotification && n.dragDetails != null) {
      deck.position.jumpTo(deck.offset + n.overscroll);
      _handOff = true;
    } else if (n is ScrollEndNotification && _handOff) {
      _handOff = false;
      final v = n.dragDetails?.primaryVelocity ?? 0, page = deck.page ?? 0;
      final to = v < -300 ? page.ceil() : (v > 300 ? page.floor() : page.round());
      deck.animateToPage(to, duration: const Duration(milliseconds: 240), curve: Curves.easeOutCubic);
    }
    return false;
  }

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
        // A long press on an app opens the edit mode, a little longer than the usual half second.
        longPressDuration: const Duration(milliseconds: 800),
        onLongPress: editing || widget.editing == null
            ? null
            : () {
                buzz();
                widget.editing!.value = true;
              },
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
                    : LongPressDraggable<int>(
                        data: spot,
                        onDragStarted: buzz,
                        childWhenDragging: Opacity(opacity: 0.3, child: cell),
                        feedback: Material(
                          type: MaterialType.transparency,
                          child: SizedBox.square(
                            dimension: 88,
                            child: Glass(
                              child: Center(
                                child: SizedBox.square(dimension: 48, child: Center(child: dragIcon)),
                              ),
                            ),
                          ),
                        ),
                        child: cell,
                      ),
              ),
            );
      final cells = [
        for (final (spot, t) in _spots.indexed)
          switch (t) {
            AppTile(:final appId, :final name) => switch (byId[appId]) {
              final a? => spotFor(
                spot,
                app(spot, appId, a.name, LaptopIcon(session: widget.session, iconKey: a.icon)),
                dragIcon: LaptopIcon(session: widget.session, iconKey: a.icon),
              ),
              // Not listed yet: show it as pinned; the laptop checks the id.
              null when apps.isEmpty => spotFor(
                spot,
                app(spot, appId, name, const Icon(LucideIcons.appWindow, size: 32, color: C.muted)),
                dragIcon: const Icon(LucideIcons.appWindow, size: 32, color: C.muted),
              ),
              null => spotFor(
                spot,
                app(spot, appId, '$name · not on the laptop', const Icon(LucideIcons.circleSlash, size: 32, color: C.muted), known: false, dim: true),
                dragIcon: const Icon(LucideIcons.circleSlash, size: 32, color: C.muted),
              ),
            },
            _ => spotFor(spot, EmptyCell(key: ValueKey('$spot:empty'), tooltip: 'Pin an app here', onTap: () => _pin(spot))),
          },
      ];
      // Two grids side by side, with two dots under them for which one you're on.
      return NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: Stack(
          children: [
            PageView(
              controller: _sub,
              children: [for (var p = 0; p < _subs; p++) DeckGrid(key: ValueKey('shortcuts-$p'), children: cells.sublist(p * DeckGrid.slots, (p + 1) * DeckGrid.slots))],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 4,
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _sub,
                  builder: (context, _) {
                    final at = _sub.hasClients && _sub.position.hasContentDimensions ? (_sub.page ?? 0).round() : 0;
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 8,
                      children: [
                        for (var p = 0; p < _subs; p++)
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(shape: BoxShape.circle, color: p == at ? C.text : C.line),
                          ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
