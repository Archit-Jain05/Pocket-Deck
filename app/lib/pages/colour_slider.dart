import 'package:flutter/material.dart';

import '../look/look.dart';

/// A slider over a strip of colour, for picking one part of a colour (its hue,
/// how strong it is, how bright). [value] is 0..1; [onChanged] runs as the thumb
/// moves and [onEnd] when the finger lifts.
class ColourSlider extends StatelessWidget {
  const ColourSlider({super.key, required this.label, required this.value, required this.colours, required this.onChanged, this.onEnd});
  final String label;
  final double value;
  final List<Color> colours; // the strip, left to right
  final ValueChanged<double> onChanged;
  final VoidCallback? onEnd;

  static const height = 32.0;

  @override
  Widget build(BuildContext context) => Semantics(
    slider: true,
    label: label,
    value: '${(value * 100).round()}%',
    increasedValue: '${((value + 0.05).clamp(0.0, 1.0) * 100).round()}%',
    decreasedValue: '${((value - 0.05).clamp(0.0, 1.0) * 100).round()}%',
    onIncrease: () {
      onChanged((value + 0.05).clamp(0.0, 1.0));
      onEnd?.call();
    },
    onDecrease: () {
      onChanged((value - 0.05).clamp(0.0, 1.0));
      onEnd?.call();
    },
    child: LayoutBuilder(
      builder: (context, box) {
        void at(double dx) => onChanged((dx / box.maxWidth).clamp(0.0, 1.0));
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (d) => at(d.localPosition.dx),
          onTapUp: (_) => onEnd?.call(),
          onHorizontalDragStart: (d) => at(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => at(d.localPosition.dx),
          onHorizontalDragEnd: (_) => onEnd?.call(),
          child: SizedBox(
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.centerLeft,
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: colours),
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: value * box.maxWidth - 12,
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Color.lerp(colours.first, colours.last, value),
                      border: Border.all(color: C.text, width: 3),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    ),
  );
}
