import 'dart:math' as math;
import 'dart:ui' show FontVariation, ImageFilter, PointMode;

import 'package:flutter/material.dart';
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
  static const watch = Color(0xFFFFB300); // amber: getting close
  static const error = Color(0xFFFF3347); // red: over
  static const compare = Color(0xFFB9C6E0);
  static const violet = Color(0xFF9257FF);
  static const glow = Color(0xFF1F7BFF); // cool light around the glass
  static const dot = Color(0x1AFFFFFF); // the ground's dot grid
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

/// Round buttons in smoked glass.
ButtonStyle roundButton() => IconButton.styleFrom(
      backgroundColor: Colors.transparent,
      foregroundColor: C.text,
      disabledBackgroundColor: Colors.transparent,
      disabledForegroundColor: C.muted.withValues(alpha: 0.4),
      fixedSize: const Size.square(40),
      minimumSize: const Size.square(40),
    ).copyWith(backgroundBuilder: _smoked);

Widget _smoked(BuildContext context, Set<WidgetState> states, Widget? child) => ClipRRect(
      borderRadius: BorderRadius.circular(20),
      child: BackdropFilter.grouped(
        filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
        child: CustomPaint(painter: _SmokedGlass(states.contains(WidgetState.disabled) ? 0.4 : 1), child: child),
      ),
    );

class _SmokedGlass extends CustomPainter {
  const _SmokedGlass(this.strength);
  final double strength;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final shape = RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2));
    const sheen = Color(0xFFB9BABD);
    void fill(Gradient g) => canvas.drawRRect(shape, Paint()..shader = g.createShader(rect));
    canvas.drawRRect(shape, Paint()..color = const Color(0xFF28292B).withValues(alpha: 0.75 * strength));
    fill(RadialGradient(center: const Alignment(-0.6, -0.8), radius: 0.75, colors: [sheen.withValues(alpha: 0.14 * strength), sheen.withValues(alpha: 0)]));
    fill(RadialGradient(center: const Alignment(0.4, 1.1), radius: 0.7, colors: [C.glow.withValues(alpha: 0.2 * strength), C.glow.withValues(alpha: 0)]));
    canvas.drawRRect(
        shape.deflate(0.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [sheen.withValues(alpha: 0.5 * strength), C.text.withValues(alpha: 0.1 * strength), C.text.withValues(alpha: 0.07 * strength), C.glow.withValues(alpha: 0.45 * strength)],
            stops: const [0.1, 0.4, 0.65, 0.95],
          ).createShader(rect));
  }

  @override
  bool shouldRepaint(_SmokedGlass old) => old.strength != strength;
}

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
    const sheen = Color(0xFFB9BABD);
    void fill(Gradient g) => canvas.drawRRect(shape, Paint()..shader = g.createShader(rect));
    fill(const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xD92A2B2D), Color(0xCC19191B), Color(0xCC131417)], stops: [0, 0.55, 1]));
    final reach = math.min(size.longestSide, 260.0);
    canvas.drawRRect(
        shape,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [sheen.withValues(alpha: 0.1), sheen.withValues(alpha: 0.045), sheen.withValues(alpha: 0)], stops: const [0, 0.55, 1])
              .createShader(Rect.fromPoints(Offset.zero, Offset(reach * 0.8, reach * 0.5))));
    fill(RadialGradient(center: const Alignment(1, 1.2), radius: reach / size.shortestSide * 0.7, colors: [C.glow.withValues(alpha: 0.12), C.glow.withValues(alpha: 0)]));
    canvas.drawRRect(
        RRect.fromRectAndRadius(rect.deflate(0.5), Radius.circular(radius - 0.5)),
        Paint()
          ..style = PaintingStyle.stroke
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [sheen.withValues(alpha: 0.5), C.text.withValues(alpha: 0.1), C.text.withValues(alpha: 0.07), C.glow.withValues(alpha: 0.45)],
            stops: const [0, 0.35, 0.7, 1],
          ).createShader(rect));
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
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onKey(k);
                        },
                        onLongPress: k != '<'
                            ? null
                            : () {
                                HapticFeedback.mediumImpact();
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
