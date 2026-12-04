import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../layout.dart';
import '../look/look.dart';

/// The pages on a wheel that drops down from the top: the names run round a
/// curve, the one in the middle large. Spin it, then tap a name (or the one in
/// the middle) to go there. Tapping outside it puts it away.
/// Gives the chosen page's index, or null.
Future<int?> pickPage(BuildContext context, List<DeckPage> pages, int current, IconData Function(PageKind) icon) => showGeneralDialog<int>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Close the page wheel',
  barrierColor: Colors.black54,
  transitionDuration: const Duration(milliseconds: 320),
  transitionBuilder: (context, a, _, child) {
    final t = CurvedAnimation(parent: a, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
    return SlideTransition(
      position: Tween(begin: const Offset(0, -1), end: Offset.zero).animate(t),
      child: child,
    );
  },
  pageBuilder: (context, _, _) => _Wheel(pages: pages, current: current, icon: icon),
);

class _Wheel extends StatefulWidget {
  const _Wheel({required this.pages, required this.current, required this.icon});
  final List<DeckPage> pages;
  final int current;
  final IconData Function(PageKind) icon;

  @override
  State<_Wheel> createState() => _WheelState();
}

const _extent = 50.0;

/// The arc's radius for a wheel this tall.
double _radius(double height) => height * 0.75;

class _WheelState extends State<_Wheel> with SingleTickerProviderStateMixin {
  // Where the wheel is, in pages (fractional while it turns); its spin and settle.
  late final _pos = AnimationController.unbounded(vsync: this, value: widget.current.toDouble());
  late var _at = widget.current;
  int get _last => widget.pages.length - 1;

  @override
  void initState() {
    super.initState();
    _pos.addListener(() {
      final at = _pos.value.round().clamp(0, _last);
      if (at != _at) {
        buzz(); // a click as each name passes the middle
        setState(() => _at = at);
      }
    });
  }

  @override
  void dispose() {
    _pos.dispose();
    super.dispose();
  }

  void _turnTo(int i) => _pos.animateTo(i.toDouble(), duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);

  void _drag(DragUpdateDetails d) => _pos.value = (_pos.value - d.delta.dy / _extent).clamp(-0.4, _last + 0.4);

  /// Lets go: it carries on a little with the flick, and settles on a name.
  void _release(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    _turnTo((_pos.value - v / _extent * 0.18).round().clamp(0, _last));
  }

  void _tap(int i) {
    if (i == _at) {
      Navigator.pop(context, i);
    } else {
      _turnTo(i);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final size = MediaQuery.sizeOf(context);
    final height = size.height * 0.86;
    final left = math.max(120.0, size.width * 0.18);
    return Align(
      alignment: Alignment.topCenter,
      child: Material(
        color: const Color(0xFF0E0F12),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(32)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: size.width,
          height: height,
          child: SafeArea(
            bottom: false,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragUpdate: _drag,
              onVerticalDragEnd: _release,
              child: LayoutBuilder(
                builder: (context, box) => AnimatedBuilder(
                  animation: _pos,
                  builder: (context, _) {
                    final r = _radius(height), mid = box.maxHeight / 2;
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        // the arc the names run round
                        Positioned.fill(child: CustomPaint(painter: _Arc(height))),
                        Positioned(
                          left: 32,
                          top: 16,
                          child: Text('Go to a page', style: t.bodySmall!.copyWith(color: C.muted)),
                        ),
                        for (var i = 0; i <= _last; i++)
                          if ((i - _pos.value).abs() < mid / _extent + 1)
                            () {
                              final p = widget.pages[i], on = i == _at;
                              // where this name is on the arc: off to the left, and turned, as it leaves the middle
                              final y = (i - _pos.value) * _extent;
                              final a = math.asin((y / r).clamp(-1.0, 1.0));
                              return Positioned(
                                left: left - (r - math.sqrt(math.max(0, r * r - y * y))),
                                top: mid + y - _extent / 2,
                                height: _extent,
                                right: 0,
                                // turned first, so a tap anywhere on the turned name reaches it
                                child: Transform.rotate(
                                  angle: a,
                                  alignment: Alignment.centerLeft,
                                  child: Opacity(
                                    opacity: (1 - y.abs() / (r * 1.3)).clamp(0.2, 1.0),
                                    child: Semantics(
                                      button: true,
                                      selected: on,
                                      label: on ? 'Open ${p.title}' : p.title,
                                      excludeSemantics: true,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _tap(i),
                                        child: Row(
                                          spacing: 16,
                                          children: [
                                            Icon(widget.icon(p.kind), size: on ? 28 : 20, color: on ? C.accent : C.muted),
                                            Flexible(
                                              child: Text(
                                                p.title,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: on ? t.headlineMedium!.copyWith(color: C.text, fontWeight: FontWeight.w600) : t.titleMedium!.copyWith(color: C.muted),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }(),
                        // a small handle at the bottom edge
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 10,
                          child: Center(
                            child: Container(
                              width: 48,
                              height: 4,
                              decoration: BoxDecoration(color: C.line, borderRadius: BorderRadius.circular(2)),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A thin arc on the left, bowing towards the names.
class _Arc extends CustomPainter {
  const _Arc(this.height);
  final double height;

  @override
  void paint(Canvas canvas, Size size) {
    final r = _radius(height);
    canvas.drawArc(
      Rect.fromCircle(center: Offset(math.max(120, size.width * 0.18) - r - 24, size.height / 2), radius: r),
      -math.pi / 2.4,
      2 * math.pi / 2.4,
      false,
      Paint()
        ..color = C.muted.withValues(alpha: 0.45)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_Arc old) => old.height != height;
}
