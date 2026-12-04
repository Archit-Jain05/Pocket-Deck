import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../layout.dart';
import '../look/look.dart';

/// The pages on a dial that drops down from the top edge of the screen: a
/// half-disc hanging from the middle of the top, the names fanned along its
/// rim and the chosen one at the bottom of the arc, large. Spin it sideways,
/// then tap a name (or the large one) to go there. Tapping outside, or
/// swiping it up, puts it away. Gives the chosen page's index, or null.
Future<int?> pickPage(BuildContext context, List<DeckPage> pages, int current, IconData Function(PageKind) icon) => showGeneralDialog<int>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Close the page dial',
  barrierColor: Colors.black, // the whole screen goes black behind the names
  transitionDuration: const Duration(milliseconds: 320),
  transitionBuilder: (context, a, _, child) {
    final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return SlideTransition(
      position: Tween(begin: const Offset(0, -1), end: Offset.zero).animate(t),
      child: child,
    );
  },
  pageBuilder: (context, _, _) => _Dial(pages: pages, current: current, icon: icon),
);

/// The angle between one page and the next along the rim.
const _step = 0.72;

class _Dial extends StatefulWidget {
  const _Dial({required this.pages, required this.current, required this.icon});
  final List<DeckPage> pages;
  final int current;
  final IconData Function(PageKind) icon;

  @override
  State<_Dial> createState() => _DialState();
}

class _DialState extends State<_Dial> with SingleTickerProviderStateMixin {
  // Where the dial is, in pages (fractional while it turns, and going on without
  // end: past the last page comes the first again); its spin and settle.
  late final _pos = AnimationController.unbounded(vsync: this, value: widget.current.toDouble());
  late var _round = widget.current; // the name at the bottom, counted without wrapping
  int get _n => widget.pages.length;
  int _page(int i) => i % _n; // Dart's % is never negative here

  @override
  void initState() {
    super.initState();
    _pos.addListener(() {
      final at = _pos.value.round();
      if (at != _round) {
        buzz(); // a click as each name passes the bottom
        setState(() => _round = at);
      }
    });
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  void _turnTo(int i) => _pos.animateTo(i.toDouble(), duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);

  void _tap(int i) {
    if (i == _round) {
      Navigator.pop(context, _page(i));
    } else {
      _turnTo(i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    // the half-disc: as wide as the screen allows, and no taller than most of it
    final radius = math.min(size.width / 2, size.height * 0.98);
    final ring = radius * 0.7; // the names' circle
    final perPage = ring * _step; // how far a finger goes to turn one page
    return Align(
      alignment: Alignment.topCenter,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (d) => _pos.value -= d.delta.dx / perPage,
        // let go: it carries on a little with the flick, and settles on a name
        onHorizontalDragEnd: (d) => _turnTo((_pos.value - (d.primaryVelocity ?? 0) / perPage * 0.18).round()),
        onVerticalDragEnd: (d) {
          if ((d.primaryVelocity ?? 0) < -300) Navigator.pop(context); // up, as it came
        },
        child: SizedBox(
          width: radius * 2,
          height: radius,
          child: AnimatedBuilder(
            animation: _pos,
            builder: (context, _) => Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 0,
                  right: 0,
                  top: 16,
                  child: Center(
                    child: Text('Go to a page', style: t.bodySmall!.copyWith(color: C.muted)),
                  ),
                ),
                // the cross, near the middle of the half-disc: leave without choosing
                Positioned(
                  left: radius - 28,
                  top: radius * 0.4 - 28,
                  width: 56,
                  height: 56,
                  child: IconButton(
                    tooltip: 'Cancel',
                    style: IconButton.styleFrom(
                      backgroundColor: const Color(0xFF1A1B1E),
                      foregroundColor: C.text,
                      side: const BorderSide(color: C.line),
                      fixedSize: const Size.square(56),
                    ),
                    icon: const Icon(LucideIcons.x, size: 24),
                    onPressed: () => Navigator.pop(context),
                  ),
                ),
                // the names within sight, counted from where the dial is: the same page
                // can come round on both sides when there are only a few
                for (var i = _pos.value.floor() - 3; i <= _pos.value.ceil() + 3; i++)
                  if (((i - _pos.value) * _step).abs() < 1.5) _name(context, i, radius, ring),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// One name on the rim, its letters bent along the circle: at its angle from
  /// straight down, the icon and each letter turned to follow the curve.
  Widget _name(BuildContext context, int i, double radius, double ring) {
    final t = Theme.of(context).textTheme;
    final p = widget.pages[_page(i)], on = i == _round;
    final a = (i - _pos.value) * _step;
    final style = on ? t.headlineSmall!.copyWith(color: C.text, fontWeight: FontWeight.w600) : t.titleMedium!.copyWith(color: C.muted);
    final arc = _ArcName(widget.icon(p.kind), p.title, style, on ? C.accent : C.muted, on ? 28 : 20);
    const height = 64.0;
    final width = arc.width + 32;
    return Positioned(
      left: radius + ring * math.sin(a) - width / 2,
      top: ring * math.cos(a) - height / 2,
      width: width,
      height: height,
      child: Transform.rotate(
        angle: -a, // the sides rise, as the rim does
        child: Opacity(
          opacity: (1 - a.abs() / 1.8).clamp(0.25, 1.0),
          child: Semantics(
            button: true,
            selected: on,
            label: on ? 'Open ${p.title}' : p.title,
            excludeSemantics: true,
            child: GestureDetector(
              key: ValueKey('page-name-$i'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _tap(i),
              child: CustomPaint(painter: _ArcPainter(arc, ring), size: Size(width, height)),
            ),
          ),
        ),
      ),
    );
  }
}

/// An icon and a title laid out as glyphs, each to be drawn on the circle.
class _ArcName {
  _ArcName(IconData icon, String title, TextStyle style, Color iconColour, double iconSize) {
    TextPainter glyph(String text, TextStyle s) => TextPainter(
      text: TextSpan(text: text, style: s),
      textDirection: TextDirection.ltr,
    )..layout();
    glyphs.add(glyph(String.fromCharCode(icon.codePoint), TextStyle(fontFamily: icon.fontFamily, package: icon.fontPackage, fontSize: iconSize, color: iconColour, height: 1)));
    gaps.add(16);
    for (final c in title.characters) {
      glyphs.add(glyph(c, style));
      gaps.add(0);
    }
    gaps.removeLast();
    gaps[0] = 16; // between the icon and the first letter
    width = glyphs.fold(0.0, (sum, g) => sum + g.width) + gaps.fold(0.0, (sum, g) => sum + g);
  }

  final glyphs = <TextPainter>[];
  final gaps = <double>[]; // after each glyph
  late final double width;
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter(this.arc, this.ring);
  final _ArcName arc;
  final double ring;

  @override
  void paint(Canvas canvas, Size size) {
    // The circle's middle is straight above this box, [ring] away.
    final cx = size.width / 2, cy = size.height / 2 - ring;
    var at = -arc.width / 2;
    for (final (i, g) in arc.glyphs.indexed) {
      final mid = at + g.width / 2, psi = mid / ring;
      canvas
        ..save()
        ..translate(cx + ring * math.sin(psi), cy + ring * math.cos(psi))
        ..rotate(-psi);
      g.paint(canvas, Offset(-g.width / 2, -g.height / 2));
      canvas.restore();
      at += g.width + (i < arc.gaps.length ? arc.gaps[i] : 0);
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) => true; // cheap, and the dial turns
}
