import 'package:flutter/material.dart';

import '../look/look.dart';
import '../protocol/msg.dart';

/// Eight little screens, each split into drop zones: halves, top/bottom,
/// quarters, thirds, two-thirds + third (both ways), full screen, centre.
/// The `op` is what Desk snaps to (see Deck.Core SnapLayout).
const snapLayouts = <List<(String op, String label, Rect share)>>[
  [('left', 'Left half', Rect.fromLTWH(0, 0, .5, 1)), ('right', 'Right half', Rect.fromLTWH(.5, 0, .5, 1))],
  [('top', 'Top half', Rect.fromLTWH(0, 0, 1, .5)), ('bottom', 'Bottom half', Rect.fromLTWH(0, .5, 1, .5))],
  [
    ('top-left', 'Top left', Rect.fromLTWH(0, 0, .5, .5)),
    ('top-right', 'Top right', Rect.fromLTWH(.5, 0, .5, .5)),
    ('bottom-left', 'Bottom left', Rect.fromLTWH(0, .5, .5, .5)),
    ('bottom-right', 'Bottom right', Rect.fromLTWH(.5, .5, .5, .5)),
  ],
  [
    ('left-third', 'Left third', Rect.fromLTWH(0, 0, 1 / 3, 1)),
    ('center-third', 'Middle third', Rect.fromLTWH(1 / 3, 0, 1 / 3, 1)),
    ('right-third', 'Right third', Rect.fromLTWH(2 / 3, 0, 1 / 3, 1)),
  ],
  [('left-two-thirds', 'Left two thirds', Rect.fromLTWH(0, 0, 2 / 3, 1)), ('right-third', 'Right third', Rect.fromLTWH(2 / 3, 0, 1 / 3, 1))],
  [('left-third', 'Left third', Rect.fromLTWH(0, 0, 1 / 3, 1)), ('right-two-thirds', 'Right two thirds', Rect.fromLTWH(1 / 3, 0, 2 / 3, 1))],
  [('maximise', 'Full screen', Rect.fromLTWH(0, 0, 1, 1))],
  [('centre', 'Centre', Rect.fromLTWH(1 / 6, 1 / 6, 2 / 3, 2 / 3))],
];

/// Shown over the Taskbar page while a window tile is dragged: drop it on a
/// zone to snap that window there.
class SnapPanel extends StatelessWidget {
  const SnapPanel({super.key, required this.title, required this.onDrop});
  final String title;
  final void Function(WinItem window, String op) onDrop;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget screen(List<(String, String, Rect)> zones) => Center(
          child: AspectRatio(
            aspectRatio: 16 / 10,
            child: LayoutBuilder(
              builder: (context, box) => Stack(children: [
                for (final (op, label, share) in zones)
                  Positioned(
                    left: share.left * box.maxWidth,
                    top: share.top * box.maxHeight,
                    width: share.width * box.maxWidth,
                    height: share.height * box.maxHeight,
                    child: _Zone(op: op, label: label, onDrop: onDrop),
                  ),
              ]),
            ),
          ),
        );
    return ColoredBox(
      color: C.bg.withValues(alpha: 0.92),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(children: [
          Text('Drop to snap $title', style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 8),
          for (final row in [snapLayouts.sublist(0, 4), snapLayouts.sublist(4)])
            Expanded(
              child: Row(spacing: 16, children: [for (final zones in row) Expanded(child: screen(zones))]),
            ),
        ]),
      ),
    );
  }
}

class _Zone extends StatelessWidget {
  const _Zone({required this.op, required this.label, required this.onDrop});
  final String op, label;
  final void Function(WinItem window, String op) onDrop;

  @override
  Widget build(BuildContext context) => DragTarget<WinItem>(
        onAcceptWithDetails: (d) => onDrop(d.data, op),
        builder: (context, over, _) => Semantics(
          label: label,
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              decoration: BoxDecoration(
                color: over.isNotEmpty ? C.accent.withValues(alpha: 0.7) : C.raised,
                border: Border.all(color: over.isNotEmpty ? C.accent : C.edge, width: 1.5),
                borderRadius: BorderRadius.circular(6),
              ),
            ),
          ),
        ),
      );
}
