import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'snap_panel.dart';
import 'tile.dart';

/// The laptop's taskbar as tiles. A tap brings a window to the front, or
/// minimises it if it's already there; × closes it; press, hold and drag
/// it onto a layout to snap it. Ten fit; with more, nine and a "more" tile
/// that lists the rest.
class WindowsPage extends StatefulWidget {
  const WindowsPage({super.key, required this.session});
  final Session session;

  @override
  State<WindowsPage> createState() => _WindowsPageState();
}

class _WindowsPageState extends State<WindowsPage> {
  WinItem? _dragging;

  Session get session => widget.session;

  void _toggle(WinItem w) => session.send(WindowCmd(hwnd: w.hwnd, op: 'toggle'));
  void _close(WinItem w) => session.send(WindowCmd(hwnd: w.hwnd, op: 'close'));

  void _drop() => setState(() => _dragging = null);

  Widget _tile(WinItem w) {
    final tile = DeckTile(
      icon: LaptopIcon(session: session, iconKey: w.icon),
      label: w.title,
      active: w.active,
      dim: w.minimised,
      onTap: () => _toggle(w),
      onClose: () => _close(w),
    );
    return LongPressDraggable<WinItem>(
      key: ValueKey(w.hwnd),
      data: w,
      onDragStarted: () {
        HapticFeedback.mediumImpact();
        setState(() => _dragging = w);
      },
      onDragEnd: (_) => _drop(),
      onDraggableCanceled: (_, _) => _drop(),
      childWhenDragging: Opacity(opacity: 0.3, child: tile),
      feedback: Material(
        type: MaterialType.transparency,
        child: SizedBox.square(dimension: 72, child: Glass(child: Center(child: SizedBox.square(dimension: 40, child: LaptopIcon(session: session, iconKey: w.icon))))),
      ),
      child: tile,
    );
  }

  void _showRest(BuildContext context, List<WinItem> rest) => showModalBottomSheet<void>(
        context: context,
        backgroundColor: C.surface,
        builder: (context) => SafeArea(
          child: ListView(shrinkWrap: true, children: [
            for (final w in rest)
              ListTile(
                leading: SizedBox.square(dimension: 32, child: LaptopIcon(session: session, iconKey: w.icon)),
                title: Text(w.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                trailing: IconButton(tooltip: 'Close ${w.title}', icon: const Icon(LucideIcons.x), onPressed: () => _close(w)),
                onTap: () {
                  _toggle(w);
                  Navigator.pop(context);
                },
              ),
          ]),
        ),
      );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: session.windows,
        builder: (context, list, _) {
          if (list.isEmpty) return const EmptyNote('No open windows');
          final grid = list.length <= DeckGrid.slots
              ? DeckGrid(children: [for (final w in list) _tile(w)])
              : DeckGrid(children: [
                  for (final w in list.take(DeckGrid.slots - 1)) _tile(w),
                  DeckTile(
                    icon: const Icon(LucideIcons.ellipsis, size: 32, color: C.muted),
                    label: '${list.length - DeckGrid.slots + 1} more',
                    onTap: () => _showRest(context, list.skip(DeckGrid.slots - 1).toList()),
                  ),
                ]);
          return Stack(children: [
            grid,
            if (_dragging case final w?)
              Positioned.fill(
                child: SnapPanel(title: w.title, onDrop: (window, op) => session.send(WindowCmd(hwnd: window.hwnd, op: op))),
              ),
          ]);
        },
      );
}
