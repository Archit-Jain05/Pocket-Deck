import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../session.dart';

bool isTablet(BuildContext context) => MediaQuery.sizeOf(context).shortestSide >= 600;

/// The deck's grid: glass tiles about 160 wide on a phone and 200 on a
/// tablet (columns sized like GridView's max-extent grid), 136 high.
/// A [Wide] child takes two columns.
class DeckGrid extends StatelessWidget {
  const DeckGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        const gap = 8.0;
        final usable = box.maxWidth - 32;
        final cols = math.max(1, (usable / ((isTablet(context) ? 200 : 160) + gap)).ceil());
        final width = (usable - gap * (cols - 1)) / cols;
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 48),
          child: Wrap(spacing: gap, runSpacing: gap, children: [
            for (final (i, child) in children.indexed)
              SizedBox(
                key: ValueKey('tile-$i'),
                width: child is Wide && cols > 1 ? width * 2 + gap : width,
                height: 136,
                child: child,
              ),
          ]),
        );
      });
}

/// A grid child two columns wide.
class Wide extends StatelessWidget {
  const Wide({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// One glass tile: an icon over up to two lines of label.
class DeckTile extends StatelessWidget {
  const DeckTile({super.key, required this.icon, required this.label, this.active = false, this.dim = false, this.onTap, this.onLongPress, this.onClose});
  final Widget icon;
  final String label;
  final bool active, dim;
  final VoidCallback? onTap, onLongPress;

  /// Shows a small × in the corner (window tiles).
  final VoidCallback? onClose;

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
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: onTap == null
                        ? null
                        : () {
                            HapticFeedback.selectionClick();
                            onTap!();
                          },
                    onLongPress: onLongPress,
                    child: Stack(children: [
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          SizedBox.square(dimension: 48, child: icon),
                          const SizedBox(height: 8),
                          Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyMedium),
                        ]),
                      ),
                      if (onClose != null)
                        Positioned(
                          top: 0,
                          right: 0,
                          child: IconButton(
                            tooltip: 'Close $label',
                            icon: const Icon(LucideIcons.x, size: 18, color: C.muted),
                            onPressed: () {
                              HapticFeedback.mediumImpact();
                              onClose!();
                            },
                          ),
                        ),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        ),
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
        builder: (context, snap) => snap.data == null
            ? Icon(fallback, size: 32, color: C.muted)
            : Image.memory(snap.data!, width: 48, height: 48, filterQuality: FilterQuality.medium, gaplessPlayback: true),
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
