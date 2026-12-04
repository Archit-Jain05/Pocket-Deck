import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../session.dart';

bool isTablet(BuildContext context) => MediaQuery.sizeOf(context).shortestSide >= 600;

/// The deck's grid: exactly 5 × 2 equal tiles filling the page, never
/// scrolling. Pages put at most [slots] cells in it; a [Wide] child takes two
/// cells side by side. Anything past ten cells isn't shown.
class DeckGrid extends StatelessWidget {
  const DeckGrid({super.key, required this.children});
  final List<Widget> children;

  static const columns = 5, rows = 2, slots = columns * rows;
  static const gap = 12.0; // your choice: between 8 and 16

  /// Cells a list of children needs (a Wide child is two).
  static int cellsFor(Iterable<Widget> children) => children.fold(0, (n, c) => n + (c is Wide ? 2 : 1));

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: LayoutBuilder(
      builder: (context, box) {
        final cellW = (box.maxWidth - gap * (columns - 1)) / columns;
        final cellH = (box.maxHeight - gap * (rows - 1)) / rows;
        // Place each child in reading order; a Wide child that won't fit at a row's end starts the next row.
        final placed = <Widget>[];
        var col = 0, row = 0;
        for (final (i, child) in children.indexed) {
          final span = child is Wide ? 2 : 1;
          if (col + span > columns) (col, row) = (0, row + 1);
          if (row >= rows) break;
          placed.add(Positioned(key: ValueKey('tile-$i'), left: col * (cellW + gap), top: row * (cellH + gap), width: span * cellW + (span - 1) * gap, height: cellH, child: child));
          col += span;
        }
        return Stack(children: placed);
      },
    ),
  );
}

/// A grid child two cells wide.
class Wide extends StatelessWidget {
  const Wide({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// One glass tile: an icon over up to two lines of label.
class DeckTile extends StatelessWidget {
  const DeckTile({
    super.key,
    required this.icon,
    required this.label,
    this.active = false,
    this.dim = false,
    this.onTap,
    this.onLongPress,
    this.longPressDuration,
    this.onClose,
    this.closeTooltip,
    this.showLabel = true,
  });
  final Widget icon;
  final String label;
  final bool active, dim;
  final VoidCallback? onTap, onLongPress;

  /// How long a press must last to count as a long one; null: the usual half second.
  final Duration? longPressDuration;

  /// Shows a small × in the corner (closing a window, removing a pinned app).
  final VoidCallback? onClose;
  final String? closeTooltip;

  /// Off: no name under the icon, which grows to fill the tile (still named for screen readers).
  final bool showLabel;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      selected: active,
      child: Opacity(
        opacity: dim ? 0.48 : 1,
        child: Glass(
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: active ? Border.all(color: C.accent, width: 2) : null,
            ),
            child: Material(
              type: MaterialType.transparency,
              child: _Pressable(
                duration: onLongPress == null ? null : longPressDuration,
                onLongPress: onLongPress,
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: onTap == null
                      ? null
                      : () {
                          onTap!();
                        },
                  // with its own duration the press is caught by [_Pressable] instead
                  onLongPress: longPressDuration == null ? onLongPress : null,
                  child: Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(8),
                        child: showLabel
                            ? Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    SizedBox.square(dimension: 48, child: Center(child: icon)),
                                    const SizedBox(height: 8),
                                    // A short tile, or large system text, cuts the name rather than overflowing.
                                    Flexible(
                                      child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyMedium),
                                    ),
                                  ],
                                ),
                              )
                            : Semantics(
                                label: label,
                                child: LayoutBuilder(
                                  builder: (context, box) => Center(
                                    child: SizedBox.square(
                                      dimension: box.biggest.shortestSide * 0.62,
                                      child: FittedBox(
                                        child: SizedBox.square(dimension: 48, child: Center(child: icon)),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                      ),
                      if (onClose != null)
                        Positioned(
                          top: 0,
                          right: 0,
                          child: IconButton(
                            tooltip: closeTooltip ?? 'Close $label',
                            icon: const Icon(LucideIcons.x, size: 18, color: C.muted),
                            onPressed: () {
                              onClose!();
                            },
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A press that counts as long after [duration] (null: no change, the child alone).
class _Pressable extends StatelessWidget {
  const _Pressable({required this.duration, required this.onLongPress, required this.child});
  final Duration? duration;
  final VoidCallback? onLongPress;
  final Widget child;

  @override
  Widget build(BuildContext context) => duration == null
      ? child
      : RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: {
            LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(() => LongPressGestureRecognizer(duration: duration), (r) => r.onLongPress = onLongPress),
          },
          child: child,
        );
}

/// A laptop icon by key, with a plain glyph until (or unless) it arrives.
class LaptopIcon extends StatelessWidget {
  const LaptopIcon({super.key, required this.session, required this.iconKey, this.fallback = LucideIcons.appWindow});
  final Session session;
  final String iconKey;
  final IconData fallback;

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: session.icon(iconKey),
    builder: (context, snap) =>
        snap.data == null ? Icon(fallback, size: 32, color: C.muted) : Image.memory(snap.data!, width: 48, height: 48, filterQuality: FilterQuality.medium, gaplessPlayback: true),
  );
}

/// A short centred note for an empty page.
class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(text, style: Theme.of(context).textTheme.bodyLarge!.copyWith(color: C.muted)),
  );
}

/// An empty spot: a dotted outline with a plus. Tap to fill it.
class EmptyCell extends StatelessWidget {
  const EmptyCell({super.key, required this.tooltip, required this.onTap});
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip,
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          onTap();
        },
        child: CustomPaint(
          painter: const _DottedOutline(),
          child: const Center(child: Icon(LucideIcons.plus, size: 32, color: C.muted)),
        ),
      ),
    ),
  );
}

class _DottedOutline extends CustomPainter {
  const _DottedOutline();

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()..addRRect(RRect.fromRectAndRadius((Offset.zero & size).deflate(1), const Radius.circular(16)));
    final paint = Paint()
      ..color = C.muted.withValues(alpha: 0.5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DottedOutline old) => false;
}
