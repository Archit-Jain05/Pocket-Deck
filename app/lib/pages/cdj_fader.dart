import 'package:flutter/material.dart';

import '../look/look.dart';

/// An upright fader after the CDJ-3000's tempo slider: a narrow slot between
/// two scales, a ridged cap with a white index line, and a small lamp at the
/// middle that lights when the cap is on it. It dresses a [Slider] that is
/// turned a quarter, so "across" here is up on the screen.
class CdjFader extends StatelessWidget {
  const CdjFader({super.key, required this.slider, required this.centred});
  final Widget slider;
  final bool centred; // the cap is on the middle mark

  @override
  Widget build(BuildContext context) => SliderTheme(
        data: SliderTheme.of(context).copyWith(
          trackHeight: 6,
          trackShape: _Slot(centred),
          thumbShape: const _Cap(),
          overlayShape: SliderComponentShape.noOverlay,
        ),
        // Turned so that up is more.
        child: RotatedBox(quarterTurns: 3, child: slider),
      );
}

class _Slot extends SliderTrackShape with BaseSliderTrackShape {
  const _Slot(this.centred);
  final bool centred;

  static const _marks = 20; // a mark every 5%

  @override
  void paint(PaintingContext context, Offset offset,
      {required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required Animation<double> enableAnimation,
      required Offset thumbCenter,
      required TextDirection textDirection,
      Offset? secondaryOffset,
      bool isEnabled = false,
      bool isDiscrete = false,
      double additionalActiveTrackHeight = 0}) {
    final track = getPreferredRect(parentBox: parentBox, offset: offset, sliderTheme: sliderTheme, isEnabled: isEnabled, isDiscrete: isDiscrete);
    final canvas = context.canvas;
    final mark = Paint()..strokeWidth = 1;
    final y = track.center.dy;
    for (var i = 0; i <= _marks; i++) {
      final x = track.left + track.width * i / _marks;
      final middle = i == _marks / 2, major = i % 5 == 0;
      final reach = middle ? 22.0 : (major ? 18.0 : 13.0);
      mark.color = middle ? const Color(0xFFF5F6F8) : C.muted.withValues(alpha: major ? 0.8 : 0.4);
      canvas.drawLine(Offset(x, y - reach), Offset(x, y - 7), mark);
      canvas.drawLine(Offset(x, y + 7), Offset(x, y + reach), mark);
    }
    // the slot, sunk into the panel
    final slot = RRect.fromRectAndRadius(track.inflate(0.5), const Radius.circular(3));
    canvas.drawRRect(slot, Paint()..color = const Color(0xFF000000));
    canvas.drawRRect(
        slot,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFF3A3D44));
    // the centre lamp, beside the middle mark
    final lamp = Offset(track.center.dx, y + 27);
    if (centred) {
      canvas.drawCircle(
          lamp,
          4,
          Paint()
            ..color = const Color(0x6635F07A)
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    }
    canvas.drawCircle(lamp, 2.5, Paint()..color = centred ? const Color(0xFF35F07A) : const Color(0xFF1C3A28));
  }
}

class _Cap extends SliderComponentShape {
  const _Cap();

  static const _long = 26.0, _wide = 40.0; // along the slot, and across it

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(_long, _wide);

  @override
  void paint(PaintingContext context, Offset center,
      {required Animation<double> activationAnimation,
      required Animation<double> enableAnimation,
      required bool isDiscrete,
      required TextPainter labelPainter,
      required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required TextDirection textDirection,
      required double value,
      required double textScaleFactor,
      required Size sizeWithOverflow}) {
    final canvas = context.canvas;
    final rect = Rect.fromCenter(center: center, width: _long, height: _wide);
    final cap = RRect.fromRectAndRadius(rect, const Radius.circular(3));
    canvas.drawShadow(Path()..addRRect(cap), const Color(0xFF000000), 4, false);
    canvas.drawRRect(
        cap,
        Paint()
          ..shader = const LinearGradient(
            colors: [Color(0xFF16181B), Color(0xFF5B5F67), Color(0xFF2A2D32), Color(0xFF5B5F67), Color(0xFF16181B)],
            stops: [0, 0.22, 0.5, 0.78, 1],
          ).createShader(rect));
    final ridge = Paint()..strokeWidth = 1;
    for (final d in const [-9.0, -6.0, 6.0, 9.0]) {
      ridge.color = const Color(0xFF0B0C0E);
      canvas.drawLine(Offset(center.dx + d, rect.top + 2), Offset(center.dx + d, rect.bottom - 2), ridge);
    }
    canvas.drawLine(
        Offset(center.dx, rect.top + 1),
        Offset(center.dx, rect.bottom - 1),
        Paint()
          ..strokeWidth = 2
          ..color = const Color(0xFFF5F6F8));
    canvas.drawRRect(
        cap,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = const Color(0xFF000000));
  }
}
