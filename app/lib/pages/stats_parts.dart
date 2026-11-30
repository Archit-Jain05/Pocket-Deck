/// The pieces the stats page's panels are made of. Figures are in the app's
/// normal font, with tabular digits so they don't jitter.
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

// The normal font has no arrows: the mono one lends them.
TextStyle _figure(TextStyle s) => s.copyWith(fontFeatures: tnum, fontFamilyFallback: const ['GeistMono']);

/// A glass panel: a caption, a big figure with something beside it, and the rest.
class Panel extends StatelessWidget {
  const Panel({super.key, required this.caption, this.note, this.value, this.aside, required this.child});
  final String caption;

  /// A word beside the caption: the game's name, or that the GPU is asleep.
  final String? note, value;
  final Widget? aside;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Glass(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (note == null)
            Text(caption, style: tag(t), maxLines: 1, overflow: TextOverflow.ellipsis)
          else
            Row(spacing: 8, children: [
              Text(caption, style: tag(t)),
              Expanded(child: Text(note!, style: t.labelSmall!.copyWith(color: C.accent), textAlign: TextAlign.end, maxLines: 1, overflow: TextOverflow.ellipsis)),
            ]),
          if (value != null)
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: Text(value!, style: _figure(t.headlineMedium!).copyWith(fontWeight: FontWeight.w600), maxLines: 1)),
              ?aside,
            ]),
          const SizedBox(height: 8),
          Expanded(child: child),
        ]),
      ),
    );
  }
}

/// A temperature beside a panel's big figure.
class Temp extends StatelessWidget {
  const Temp(this.celsius, {super.key});
  final double? celsius;

  @override
  Widget build(BuildContext context) =>
      Text(celsius == null ? dash : '${celsius!.round()}°', style: _figure(Theme.of(context).textTheme.titleLarge!).copyWith(color: tempColor(celsius)));
}

/// A name on the left, its figure on the right.
class Line extends StatelessWidget {
  const Line(this.label, this.value, {super.key, this.color});
  final String label, value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall!;
    return LayoutBuilder(
      builder: (context, box) => Row(spacing: 8, children: [
        Expanded(child: Text(label, style: style.copyWith(color: C.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
        // A figure wider than the panel shrinks to fit it.
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth - 8),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: _figure(style).copyWith(color: color ?? C.text))),
        ),
      ]),
    );
  }
}

/// A list of unknown length: shrunk to fit its panel when there's too much, so
/// nothing is cut off or scrolls.
class Shrink extends StatelessWidget {
  const Shrink({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, box) => Align(
          alignment: Alignment.topCenter,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(width: box.maxWidth, child: Column(mainAxisSize: MainAxisSize.min, children: children)),
          ),
        ),
      );
}

/// How full something is, 0..1. Amber from 90%.
class Bar extends StatelessWidget {
  const Bar(this.part, {super.key, this.color});
  final double? part;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 8,
        width: double.infinity,
        child: CustomPaint(painter: _BarPainter(part ?? 0, color ?? ((part ?? 0) >= 0.9 ? C.watch : C.accent))),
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

/// Upright bars, one for each processor's load (0..100).
class Cores extends StatelessWidget {
  const Cores(this.loads, {super.key});
  final List<double> loads;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Core loads: ${loads.map((l) => '${l.round()}%').join(', ')}',
        child: SizedBox.expand(child: CustomPaint(painter: _CorePainter(loads))),
      );
}

class _CorePainter extends CustomPainter {
  const _CorePainter(this.loads);
  final List<double> loads;

  @override
  void paint(Canvas canvas, Size size) {
    final step = size.width / loads.length;
    for (final (i, load) in loads.indexed) {
      Rect bar(double height) => Rect.fromLTWH(i * step + 1, size.height - height, step - 2, height);
      canvas.drawRect(bar(size.height), Paint()..color = C.line);
      canvas.drawRect(bar(size.height * (load / 100).clamp(0, 1)), Paint()..color = load >= 90 ? C.watch : C.accent);
    }
  }

  @override
  bool shouldRepaint(_CorePainter old) => old.loads != loads;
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
