import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A split-flap card, as on a desk flip clock: [text] on a dark card split
/// across the middle by its hinge. When the text changes, the old top half
/// falls forward over the hinge, showing the new one behind it, and the new
/// bottom half drops into place with a small bounce. Fills the size it's
/// given; [label] sits small in the top left corner (AM or PM).
class FlipCard extends StatefulWidget {
  const FlipCard(this.text, {super.key, required this.style, this.label, this.labelStyle, this.duration = const Duration(milliseconds: 680)});
  final String text;
  final String? label;
  final TextStyle style;
  final TextStyle? labelStyle;
  final Duration duration;

  @override
  State<FlipCard> createState() => _FlipCardState();
}

class _FlipCardState extends State<FlipCard> with SingleTickerProviderStateMixin {
  late final _flip = AnimationController(vsync: this, duration: widget.duration);
  (String, String?)? _old; // the face falling away

  @override
  void didUpdateWidget(FlipCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ((oldWidget.text, oldWidget.label) == (widget.text, widget.label)) return;
    if (MediaQuery.disableAnimationsOf(context)) return;
    _old = (oldWidget.text, oldWidget.label);
    _flip.forward(from: 0);
  }

  @override
  void dispose() {
    _flip.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final size = box.biggest;
        final r = Radius.circular(size.height * 0.07);
        Widget face((String, String?) f) => _Face(f.$1, f.$2, size: size, style: widget.style, labelStyle: widget.labelStyle);
        final now = (widget.text, widget.label);
        return DecoratedBox(
          // lifted off the desk a little
          decoration: BoxDecoration(
            borderRadius: BorderRadius.all(r),
            boxShadow: [BoxShadow(color: const Color(0xCC000000), blurRadius: size.height * 0.12, offset: Offset(0, size.height * 0.04))],
          ),
          child: AnimatedBuilder(
            animation: _flip,
            builder: (context, _) {
              final old = _old;
              if (!_flip.isAnimating || old == null) {
                return Stack(children: [ClipRRect(borderRadius: BorderRadius.all(r), child: face(now)), _Hinge(size)]);
              }
              final v = _flip.value;
              final quarter = math.pi / 2;
              // Up to halfway the old top half falls to edge-on; then the new bottom half falls flat and bounces.
              final falling = v < 0.5;
              final t = falling ? v / 0.5 : (v - 0.5) / 0.5;
              final angle = falling ? Curves.easeIn.transform(t) * quarter : _land(t) * quarter;
              final shade = angle / quarter * 0.55;
              return Stack(children: [
                Column(children: [
                  _Half(top: true, radius: r, size: size, child: face(now)),
                  _Half(
                    top: false,
                    radius: r,
                    size: size,
                    // in the falling flap's shadow, more as it comes down
                    child: Stack(fit: StackFit.expand, children: [face(old), ColoredBox(color: Color.fromRGBO(0, 0, 0, falling ? 0.25 * t : 0.25 * (1 - t)))]),
                  ),
                ]),
                if (falling)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: size.height / 2,
                    child: _Flap(angle: angle, hinge: Alignment.bottomCenter, depth: size.height, shade: shade, child: _Half(top: true, radius: r, size: size, child: face(old))),
                  )
                else
                  Positioned(
                    left: 0,
                    right: 0,
                    top: size.height / 2,
                    height: size.height / 2,
                    child: _Flap(angle: -angle, hinge: Alignment.topCenter, depth: size.height, shade: shade, child: _Half(top: false, radius: r, size: size, child: face(now))),
                  ),
                _Hinge(size),
              ]);
            },
          ),
        );
      });

  /// How far the new bottom half still stands up (1 upright, 0 flat): it
  /// falls, hits the stop and rebounds a little before it settles.
  static double _land(double t) {
    if (t < 0.7) return 1 - Curves.easeIn.transform(t / 0.7);
    return math.sin((t - 0.7) / 0.3 * math.pi) * 0.09;
  }
}

/// The card with its figures, full size.
class _Face extends StatelessWidget {
  const _Face(this.text, this.label, {required this.size, required this.style, this.labelStyle});
  final String text;
  final String? label;
  final Size size;
  final TextStyle style;
  final TextStyle? labelStyle;

  @override
  Widget build(BuildContext context) {
    final h = size.height;
    // margins in proportion to the card, so the figures scale with it
    final across = size.width * 0.08, down = h * 0.1;
    return SizedBox.fromSize(
      size: size,
      child: Stack(fit: StackFit.expand, children: [
        // a touch lighter above the hinge than below, as the light falls on it
        const DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xFF1C2535), Color(0xFF161E2B), Color(0xFF111824), Color(0xFF0D131D)],
              stops: [0, 0.5, 0.5, 1],
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(horizontal: across, vertical: down),
          child: FittedBox(child: Text(text, style: style, textAlign: TextAlign.center)),
        ),
        if (label case final label?)
          Positioned(
            left: h * 0.08,
            top: h * 0.07,
            child: Text(label, style: (labelStyle ?? style).copyWith(fontSize: h * 0.1, height: 1)),
          ),
      ]),
    );
  }
}

/// The top or bottom half of a face, cut along the hinge.
class _Half extends StatelessWidget {
  const _Half({required this.top, required this.radius, required this.size, required this.child});
  final bool top;
  final Radius radius;
  final Size size;
  final Widget child;

  @override
  Widget build(BuildContext context) => ClipRRect(
        borderRadius: top ? BorderRadius.vertical(top: radius) : BorderRadius.vertical(bottom: radius),
        child: SizedBox(
          width: size.width,
          height: size.height / 2,
          child: OverflowBox(
            alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
            minHeight: size.height,
            maxHeight: size.height,
            child: child,
          ),
        ),
      );
}

/// A half turning on the hinge, darker the further it's turned from the light.
class _Flap extends StatelessWidget {
  const _Flap({required this.angle, required this.hinge, required this.depth, required this.shade, required this.child});
  final double angle, depth, shade;
  final Alignment hinge;
  final Widget child;

  @override
  Widget build(BuildContext context) => Transform(
        alignment: hinge,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 1 / (depth * 2.6)) // perspective: the free edge grows as it comes forward
          ..rotateX(angle),
        child: Stack(fit: StackFit.expand, children: [child, ColoredBox(color: Color.fromRGBO(0, 0, 0, shade))]),
      );
}

/// The gap across the middle, with the pins either side that the cards hang on.
class _Hinge extends StatelessWidget {
  const _Hinge(this.size);
  final Size size;

  @override
  Widget build(BuildContext context) {
    final h = size.height;
    final gap = math.max(2.0, h * 0.012);
    final pin = Size(math.max(3.0, size.width * 0.018), h * 0.09);
    return Positioned.fill(
      child: IgnorePointer(
        child: Stack(children: [
          Positioned(left: 0, right: 0, top: h / 2 - gap / 2, height: gap, child: const ColoredBox(color: Color(0xFF000000))),
          for (final left in [true, false])
            Positioned(
              left: left ? 0 : null,
              right: left ? null : 0,
              top: h / 2 - pin.height / 2,
              width: pin.width,
              height: pin.height,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFF05080D),
                  borderRadius: BorderRadius.horizontal(
                    left: left ? Radius.zero : Radius.circular(pin.width),
                    right: left ? Radius.circular(pin.width) : Radius.zero,
                  ),
                ),
              ),
            ),
        ]),
      ),
    );
  }
}
