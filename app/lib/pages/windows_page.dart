import 'package:flutter/material.dart';

import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';

/// The laptop's taskbar as tiles. A tap brings a window to the front, or
/// minimises it if it's already there.
class WindowsPage extends StatelessWidget {
  const WindowsPage({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: session.windows,
        builder: (context, list, _) => list.isEmpty
            ? const EmptyNote('No open windows')
            : DeckGrid(children: [
                for (final w in list)
                  DeckTile(
                    key: ValueKey(w.hwnd),
                    icon: LaptopIcon(session: session, iconKey: w.icon),
                    label: w.title,
                    active: w.active,
                    dim: w.minimised,
                    onTap: () => session.send(WindowCmd(hwnd: w.hwnd, op: 'toggle')),
                    onClose: () => session.send(WindowCmd(hwnd: w.hwnd, op: 'close')),
                  ),
              ]),
      );
}
