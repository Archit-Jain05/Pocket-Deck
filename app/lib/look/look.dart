import 'dart:async';
import 'dart:ui' show FontVariation, PointMode;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

// Copied from Montrack (MoneyMind lib/main.dart class C, lib/look.dart), dark
// mode only: a black ground with a dot grid, grey smoked glass, dot-matrix and
// monospace figures, and vivid colours that each mean one thing.

class C {
  static const bg = Color(0xFF000000);
  static const surface = Color(0xFF1A1B1E);
  static const raised = Color(0xFF232428);
  static const line = Color(0xFF2A2B30);
  static const text = Color(0xFFFFFFFF);
  static const muted = Color(0xFFB2B2BC); // 9.9:1 on black
  static const accent = Color(0xFF2F95FF); // blue: good, and the main action
  static const onAccent = Color(0xFF000000);
  static const good = Color(0xFF34C759); // green: a healthy battery
  static const watch = Color(0xFFFFB300); // amber: getting close
  static const error = Color(0xFFFF3347); // red: over
  static const compare = Color(0xFFB9C6E0);
  static const violet = Color(0xFF9257FF);
  static const glow = Color(0xFF1F7BFF); // cool light around the glass
  static const edge = Color(0xFF1E3A8A); // dark blue: the tiles' border
  static const dot = Color(0x1AFFFFFF); // the ground's dot grid
}

/// A short, crisp vibration for a pressed button, straight from Android's
/// vibrator (MainActivity.kt), so it's felt even with the phone's system
/// touch vibration turned off.
void buzz() => const MethodChannel('deck/buzz').invokeMethod<void>('click').ignore();

/// A click the moment something pressable is touched, for the whole app. It
/// waits an instant first, so a swipe that starts on a tile stays silent (a
/// quicker tap clicks as the finger lifts). What isn't a plain press (the
/// trackpad, sliders, drags, long presses of their own) calls [buzz] itself.
class PressBuzz extends StatefulWidget {
  const PressBuzz({super.key, required this.child});
  final Widget child;

  @override
  State<PressBuzz> createState() => _PressBuzzState();
}

class _PressBuzzState extends State<PressBuzz> {
  static const _settle = Duration(milliseconds: 40); // too short to feel as lag
  static const _slop = 6.0;
  Timer? _wait;
  int? _pointer;
  var _from = Offset.zero;

  /// Is there something under this touch that a tap would work?
  bool _pressable(PointerDownEvent e) {
    final hit = HitTestResult();
    WidgetsBinding.instance.hitTestInView(hit, e.position, e.viewId);
    return hit.path.any((h) => switch (h.target) {
          final RenderSemanticsAnnotations r => r.properties.onTap != null,
          final RenderSemanticsGestureHandler r => r.onTap != null,
          _ => false,
        });
  }

  void _down(PointerDownEvent e) {
    _wait?.cancel();
    _pointer = null;
    if (!_pressable(e)) return;
    _pointer = e.pointer;
    _from = e.position;
    _wait = Timer(_settle, buzz);
  }

  void _move(PointerMoveEvent e) {
    if (e.pointer == _pointer && (e.position - _from).distance > _slop) _wait?.cancel();
  }

  void _up(PointerUpEvent e) {
    if (e.pointer != _pointer || !(_wait?.isActive ?? false)) return;
    _wait!.cancel();
    buzz();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: _down,
        onPointerMove: _move,
        onPointerUp: _up,
        onPointerCancel: (_) => _wait?.cancel(),
        child: widget.child,
      );
}

/// Tabular figures so numbers line up.
const tnum = [FontFeature.tabularFigures()];

/// Figures: monospace, so numbers read as data and line up.
TextStyle mono(TextStyle s, {double weight = 600}) => s.copyWith(
      fontFamily: 'GeistMono',
      fontFamilyFallback: const ['Rubik'],
      fontVariations: [FontVariation('wght', weight)],
      fontFeatures: tnum,
    );

/// Big numbers: dot-matrix.
TextStyle dots(TextStyle s) => s.copyWith(
      fontFamily: 'Doto',
      fontFamilyFallback: const ['GeistMono', 'Rubik'],
      fontVariations: const [FontVariation('wght', 900), FontVariation('ROND', 100)],
      letterSpacing: 0,
    );

/// Small captions under figures: "CPU", "FPS".
TextStyle tag(TextTheme t) => mono(t.labelSmall!, weight: 500).copyWith(letterSpacing: 1, color: C.muted);

/// Round icon buttons: just the icon, no frosted circle behind it.
ButtonStyle roundButton() => IconButton.styleFrom(
      backgroundColor: Colors.transparent,
      foregroundColor: C.text,
      disabledBackgroundColor: Colors.transparent,
      disabledForegroundColor: C.muted.withValues(alpha: 0.4),
      fixedSize: const Size.square(40),
      minimumSize: const Size.square(40),
    );

/// A sheet of smoked glass: grey and see-through, one soft reflection across
/// the corner, a thin rim, and a hint of blue at the bottom right.
class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 16});
  final Widget child;
  final double radius;

  @override
  Widget build(BuildContext context) => DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          boxShadow: [BoxShadow(color: C.glow.withValues(alpha: 0.14), blurRadius: 20, blurStyle: BlurStyle.outer)],
        ),
        child: CustomPaint(painter: _Sheet(radius), child: child),
      );
}

class _Sheet extends CustomPainter {
  const _Sheet(this.radius);
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    const white = Color(0xFFFFFFFF);
    void fill(Gradient g) => canvas.drawRRect(shape, Paint()..shader = g.createShader(rect));
    LinearGradient down(List<Color> colors, List<double> stops) =>
        LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: colors, stops: stops);

    // The body: see-through smoked glass, lighter at the top.
    fill(down(const [Color(0xD9303236), Color(0xCC1A1B1F), Color(0xD9101114)], const [0, 0.5, 1]));
    // Light gathering along the bottom edge, as it does in thick glass.
    fill(RadialGradient(center: const Alignment(0, 1.5), radius: 1, colors: [C.glow.withValues(alpha: 0.28), C.glow.withValues(alpha: 0)]));
    // The gloss: a curved reflection over the top half.
    canvas.save();
    canvas.clipRRect(shape.deflate(3));
    final gloss = Path()
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height * 0.34)
      ..quadraticBezierTo(size.width / 2, size.height * 0.56, 0, size.height * 0.44)
      ..close();
    canvas.drawPath(gloss, Paint()..shader = down([white.withValues(alpha: 0.08), white.withValues(alpha: 0.015)], const [0, 1]).createShader(Rect.fromLTWH(0, 0, size.width, size.height * 0.5)));
    canvas.restore();
    // The bevel: a bright lip at the top, shadow in the middle, a faint catch at the bottom.
    canvas.drawRRect(
        shape.deflate(2.25),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..shader = down([white.withValues(alpha: 0.2), white.withValues(alpha: 0.025), white.withValues(alpha: 0), white.withValues(alpha: 0.07)], const [0, 0.3, 0.7, 1]).createShader(rect));
    // A dark blue border all the way round.
    canvas.drawRRect(
        shape.deflate(0.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = C.edge);
  }

  @override
  bool shouldRepaint(_Sheet old) => old.radius != radius;
}

/// What every screen sits on: black with a faint grid of dots.
class DotGround extends StatelessWidget {
  const DotGround({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        color: C.bg,
        child: Stack(fit: StackFit.expand, children: [
          const RepaintBoundary(child: CustomPaint(painter: _Dots())),
          child,
        ]),
      );
}

class _Dots extends CustomPainter {
  const _Dots();

  @override
  void paint(Canvas canvas, Size size) {
    const step = 16.0;
    canvas.drawPoints(
      PointMode.points,
      [for (var y = step / 2; y < size.height; y += step) for (var x = step / 2; x < size.width; x += step) Offset(x, y)],
      Paint()
        ..color = C.dot
        ..strokeWidth = 1.6
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_Dots old) => false;
}

/// A digit pad in glass keys, after Montrack's amount pad. '<' deletes;
/// holding it clears.
class KeyPad extends StatelessWidget {
  const KeyPad({super.key, required this.onKey});
  final ValueChanged<String> onKey;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget key(String k) => Expanded(
          child: k == ' '
              ? const SizedBox.shrink()
              : Semantics(
                  button: true,
                  excludeSemantics: true,
                  label: k == '<' ? 'Delete' : k,
                  child: Glass(
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: () => onKey(k),
                        onLongPress: k != '<'
                            ? null
                            : () {
                                for (var i = 0; i < 6; i++) {
                                  onKey(k);
                                }
                              },
                        child: SizedBox(
                          height: 56,
                          child: Center(child: k == '<' ? const Icon(LucideIcons.delete, size: 24, color: C.text) : Text(k, style: mono(t.headlineSmall!))),
                        ),
                      ),
                    ),
                  ),
                ),
        );
    return Column(mainAxisSize: MainAxisSize.min, children: [
      for (final (i, row) in const ['123', '456', '789', ' 0<'].indexed) ...[
        if (i > 0) const SizedBox(height: 8),
        Row(children: [
          for (final (j, k) in row.split('').indexed) ...[if (j > 0) const SizedBox(width: 8), key(k)],
        ]),
      ],
    ]);
  }
}
