import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';

/// The laptop's taskbar as tiles. A tap brings a window to the front, or
/// minimises it if it's already there. Ten fit; with more, nine and a
/// "more" tile that lists the rest.
class WindowsPage extends StatelessWidget {
  const WindowsPage({super.key, required this.session});
  final Session session;

  void _toggle(WinItem w) => session.send(WindowCmd(hwnd: w.hwnd, op: 'toggle'));
  void _close(WinItem w) => session.send(WindowCmd(hwnd: w.hwnd, op: 'close'));

  Widget _tile(WinItem w) => DeckTile(
        key: ValueKey(w.hwnd),
        icon: LaptopIcon(session: session, iconKey: w.icon),
        label: w.title,
        active: w.active,
        dim: w.minimised,
        onTap: () => _toggle(w),
        onClose: () => _close(w),
      );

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
          if (list.length <= DeckGrid.slots) return DeckGrid(children: [for (final w in list) _tile(w)]);
          final shown = list.take(DeckGrid.slots - 1).toList();
          final rest = list.skip(DeckGrid.slots - 1).toList();
          return DeckGrid(children: [
            for (final w in shown) _tile(w),
            DeckTile(
              icon: const Icon(LucideIcons.ellipsis, size: 32, color: C.muted),
              label: '${rest.length} more',
              onTap: () => _showRest(context, rest),
            ),
          ]);
        },
      );
}
