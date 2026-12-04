/// The pieces the stats page's rows are made of.
library;

import 'package:flutter/material.dart';

import '../look/look.dart';

const dash = '—';

Color tempColor(double? t) => t == null ? C.muted : (t >= 90 ? C.error : (t >= 80 ? C.watch : C.muted));

String percent(double? v) => v == null ? dash : '${v.round()}%';
String whole(double? v, String unit) => v == null ? dash : '${v.round()} $unit';
String gigabytes(int? used, int? total) => used == null || total == null ? dash : '${(used / 1e9).toStringAsFixed(1)} / ${(total / 1e9).toStringAsFixed(1)} GB';
String megabytes(double? bytesPerSecond) => bytesPerSecond == null ? dash : (bytesPerSecond / 1e6).toStringAsFixed(1);
String megabits(double bytesPerSecond) => (bytesPerSecond * 8 / 1e6).toStringAsFixed(1);

/// A temperature beside a panel's big figure.
class Temp extends StatelessWidget {
  const Temp(this.celsius, {super.key});
  final double? celsius;

  @override
  Widget build(BuildContext context) =>
      Text(celsius == null ? dash : '${celsius!.round()}°', style: Theme.of(context).textTheme.titleLarge!.copyWith(fontFeatures: tnum, fontFamilyFallback: const ['GeistMono']).copyWith(color: tempColor(celsius)));
}

/// How full something is, 0..1. Amber from 90%.
/// [value] eased from the last one it had (0.6 s), so a reading slides to its
/// new place instead of jumping; at once with animations off. Null stays null.
class Smooth extends StatelessWidget {
  const Smooth(this.value, {super.key, required this.builder});
  final double? value;
  final Widget Function(BuildContext context, double? value) builder;

  @override
  Widget build(BuildContext context) {
    final v = value;
    if (v == null || !v.isFinite) return builder(context, null);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: v),
      duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 600),
      curve: Curves.easeOutCubic,
      builder: (context, eased, _) => builder(context, eased),
    );
  }
}

class Bar extends StatelessWidget {
  const Bar(this.part, {super.key, this.color});
  final double? part;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 8,
        width: double.infinity,
        child: Smooth(
          part ?? 0,
          builder: (context, eased) => CustomPaint(painter: _BarPainter(eased ?? 0, color ?? ((part ?? 0) >= 0.9 ? C.watch : C.accent))),
        ),
      );
}

class _BarPainter extends CustomPainter {
  const _BarPainter(this.part, this.color);
  final double part;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    RRect bar(double width) => RRect.fromRectAndRadius(Rect.fromLTWH(0, 2, width, size.height - 4), const Radius.circular(2));
    canvas.drawRRect(bar(size.width), Paint()..color = C.line);
    canvas.drawRRect(bar(size.width * part.clamp(0, 1)), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_BarPainter old) => old.part != part || old.color != color;
}

/// A minute of history, newest at the right: a glowing line like Montrack's run chart.
class History extends StatelessWidget {
  const History({super.key, required this.values, required this.color, required this.floor});
  final List<double?> values;
  final Color color;
  final double floor; // the top of the scale is at least this

  @override
  Widget build(BuildContext context) => SizedBox.expand(child: CustomPaint(painter: _LinePainter(values, color, floor)));
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.values, this.color, this.floor);
  final List<double?> values;
  final Color color;
  final double floor;

  @override
  void paint(Canvas canvas, Size size) {
    var top = floor;
    for (final v in values) {
      if (v != null && v > top) top = v;
    }
    final path = Path(), fill = Path();
    var drawing = false;
    var last = 0.0;
    void closeFill() {
      if (drawing) {
        fill
          ..lineTo(last, size.height)
          ..close();
      }
      drawing = false;
    }

    for (final (j, v) in values.indexed) {
      if (v == null) {
        closeFill();
        continue;
      }
      final p = Offset(size.width * (60 - values.length + j) / 59, size.height * (1 - v / top));
      if (drawing) {
        path.lineTo(p.dx, p.dy);
      } else {
        path.moveTo(p.dx, p.dy);
        fill.moveTo(p.dx, size.height);
      }
      fill.lineTo(p.dx, p.dy);
      last = p.dx;
      drawing = true;
    }
    closeFill();
    canvas.drawPath(
        fill,
        Paint()
          ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0)])
              .createShader(Offset.zero & size));
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_LinePainter old) => true;
}
