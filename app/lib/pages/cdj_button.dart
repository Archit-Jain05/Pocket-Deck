import 'dart:async';

import 'package:flutter/material.dart';

import '../look/look.dart';

/// A round DJ-deck button, after Pioneer's CDJ transport keys: a brushed dark
/// cap inside an illuminated ring. Lit it glows; blinking it pulses on and off,
/// as a paused deck's PLAY/PAUSE does.
class CdjButton extends StatefulWidget {
  const CdjButton({super.key, required this.label, required this.colour, required this.child, required this.onTap, this.lit = true, this.blink = false});
  final String label; // for screen readers
  final Color colour;
  final Widget child;
  final VoidCallback onTap;
  final bool lit, blink;

  static const green = Color(0xFF35F07A);

  @override
  State<CdjButton> createState() => CdjButtonState();
}

class CdjButtonState extends State<CdjButton> {
  static const _beat = Duration(milliseconds: 500);
  Timer? _timer;
  var _dark = false; // the blink's off half
  var _down = false;

  /// Whether the ring is glowing right now.
  bool get glowing => widget.lit && !_dark;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _arm();
  }

  @override
  void didUpdateWidget(CdjButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    _arm();
  }

  void _arm() {
    final blink = widget.blink && !MediaQuery.disableAnimationsOf(context);
    if (!blink) {
      _timer?.cancel();
      _timer = null;
      _dark = false;
    } else {
      _timer ??= Timer.periodic(_beat, (_) => setState(() => _dark = !_dark));
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Semantics(
        label: widget.label,
        button: true,
        child: AspectRatio(
          aspectRatio: 1,
          child: LayoutBuilder(builder: (context, box) {
            final size = box.biggest.shortestSide;
            final bezel = size * 0.045, ring = size * 0.025; // a thin lit line
            final colour = Color.lerp(widget.colour, Colors.black, glowing ? 0.2 : 0.72)!;
            return AnimatedScale(
              scale: _down ? 0.95 : 1,
              duration: const Duration(milliseconds: 80),
              child: DecoratedBox(
                // the machined bezel
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF55585F), Color(0xFF121316)]),
                  boxShadow: [BoxShadow(color: Color(0xAA000000), blurRadius: 8, offset: Offset(0, 3))],
                ),
                child: Padding(
                  padding: EdgeInsets.all(bezel),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 120),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: colour,
                      boxShadow: [if (glowing) BoxShadow(color: widget.colour.withValues(alpha: 0.18), blurRadius: size * 0.06)],
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(ring),
                      child: DecoratedBox(
                        // the cap, lit from above
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(center: Alignment(0, -0.6), radius: 1.1, colors: [Color(0xFF4A4D54), Color(0xFF222429), Color(0xFF0D0E10)], stops: [0, 0.55, 1]),
                          border: Border.fromBorderSide(BorderSide(color: Color(0xFF000000), width: 1.5)),
                        ),
                        child: Material(
                          type: MaterialType.transparency,
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: widget.onTap,
                            onHighlightChanged: (v) => setState(() => _down = v),
                            child: Center(
                              child: IconTheme(
                                data: IconThemeData(color: glowing ? widget.colour : C.muted, size: size * 0.24),
                                child: widget.child,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
      );
}
