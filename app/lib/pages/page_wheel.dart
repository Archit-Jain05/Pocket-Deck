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

/// What [pickPage] gives when the page settings icon is tapped instead of a page.
const editPagesChoice = -1;

/// While the dial is open, the phone's volume keys spin it: a page back (-1) or
/// on (1). The deck turns its own pages with them otherwise.
final dialKeys = ValueNotifier<void Function(int)?>(null);

/// The angle between one page and the next along the rim.
const _step = 0.84;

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
  late var _target = widget.current; // where it is heading, so quick key presses add up
  int get _n => widget.pages.length;
  int _page(int i) => i % _n; // Dart's % is never negative here

  @override
  void initState() {
    super.initState();
    dialKeys.value = (step) => _turnTo(_target + step);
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
    dialKeys.value = null;
    _pos.dispose();
    super.dispose();
  }

  void _turnTo(int i) {
    _target = i;
    _pos.animateTo(i.toDouble(), duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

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
    // The dial hangs from the top; the page settings are a small icon in the bottom right corner.
    return Stack(
      fit: StackFit.expand,
      children: [
        Positioned(
          right: 16,
          bottom: 16,
          child: SafeArea(
            child: IconButton(
              tooltip: 'Edit pages',
              style: IconButton.styleFrom(foregroundColor: C.muted, fixedSize: const Size.square(40), minimumSize: const Size.square(40)),
              icon: const Icon(LucideIcons.layoutGrid, size: 20),
              onPressed: () => Navigator.pop(context, editPagesChoice),
            ),
          ),
        ),
        Align(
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
                    // under everything: the glow behind the chosen name, and the ticks round the rim
                    Positioned.fill(child: CustomPaint(painter: _Rim(_pos.value, ring))),
                    // 3: the chosen page's icon, large and faint, in the empty middle
                    Positioned(
                      left: radius - 48,
                      top: radius * 0.5 - 48,
                      width: 96,
                      height: 96,
                      child: IgnorePointer(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          child: Icon(widget.icon(widget.pages[_page(_round)].kind), key: ValueKey(_page(_round)), size: 96, color: C.accent.withValues(alpha: 0.16)),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 16,
                      child: Center(
                        child: Text('Go to a page', style: t.bodyLarge!.copyWith(color: C.muted)),
                      ),
                    ),
                    // the cross, near the middle of the half-disc: leave without choosing
                    Positioned(
                      left: radius - 28,
                      top: radius * 0.25 - 28,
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
        ),
      ],
    );
  }

  /// One name on the rim, its letters bent along the circle: at its angle from
  /// straight down, the icon and each letter turned to follow the curve.
  Widget _name(BuildContext context, int i, double radius, double ring) {
    final t = Theme.of(context).textTheme;
    final p = widget.pages[_page(i)], on = i == _round;
    final a = (i - _pos.value) * _step;
    final style = on ? t.headlineLarge!.copyWith(color: C.text, fontWeight: FontWeight.w600) : t.titleLarge!.copyWith(color: C.muted);
    final arc = _ArcName(widget.icon(p.kind), p.title, style, on ? C.accent : C.muted, on ? 40 : 26);
    const height = 80.0;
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

/// The ticks round the rim, a major one for each page with three small ones
/// between, turning with the dial (the chosen page's tick longer and blue), and
/// a soft glow behind the name at the bottom.
class _Rim extends CustomPainter {
  const _Rim(this.pos, this.ring);
  final double pos, ring;

  @override
  void paint(Canvas canvas, Size size) {
    final centre = Offset(size.width / 2, 0);
    final chosen = pos.round();
    // the glow: where the chosen name is, fading out round it
    final a = (chosen - pos) * _step;
    final at = centre + Offset(math.sin(a), math.cos(a)) * ring;
    canvas.drawCircle(
      at,
      ring * 0.55,
      Paint()..shader = RadialGradient(colors: [C.accent.withValues(alpha: 0.26), C.accent.withValues(alpha: 0)]).createShader(Rect.fromCircle(center: at, radius: ring * 0.55)),
    );
    // the ticks, on a circle outside the names
    final out = ring * 1.2;
    const sub = 4; // ticks to a page
    for (var j = (pos * sub).floor() - 14; j <= (pos * sub).ceil() + 14; j++) {
      final ang = (j / sub - pos) * _step;
      if (ang.abs() > 1.45) continue;
      final major = j % sub == 0, picked = major && j ~/ sub == chosen;
      final len = picked ? 24.0 : (major ? 14.0 : 7.0);
      final fade = (1 - ang.abs() / 1.6).clamp(0.2, 1.0);
      final d = Offset(math.sin(ang), math.cos(ang));
      canvas.drawLine(
        centre + d * out,
        centre + d * (out - len),
        Paint()
          ..color = (picked ? C.accent : C.muted).withValues(alpha: (picked ? 1.0 : (major ? 0.6 : 0.28)) * fade)
          ..strokeWidth = picked ? 3 : 2
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_Rim old) => old.pos != pos || old.ring != ring;
}
