import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// OLED burn-in care for a screen that stays on: everything shifts by up to
/// 2 px in a slow circle once a minute, and after two minutes without a
/// touch a 50% dark veil comes down. The touch that lifts it does nothing
/// else. While [keepBright] is true (a game is on) it never dims.
class BurnInGuard extends StatefulWidget {
  const BurnInGuard({
    super.key,
    required this.child,
    this.keepBright,
    this.idle = const Duration(minutes: 2),
    this.shiftEvery = const Duration(minutes: 1),
  });

  final Widget child;
  final ValueListenable<bool>? keepBright;
  final Duration idle, shiftEvery;

  @override
  State<BurnInGuard> createState() => _BurnInGuardState();
}

class _BurnInGuardState extends State<BurnInGuard> {
  // A slow circle around the centre, 2 px out at most.
  static const _path = [
    Offset(0, 0), Offset(2, 0), Offset(2, 2), Offset(0, 2), Offset(-2, 2),
    Offset(-2, 0), Offset(-2, -2), Offset(0, -2), Offset(2, -2),
  ];

  late final Timer _shift;
  Timer? _idle;
  var _step = 0;
  var _dim = false;

  bool get _keepBright => widget.keepBright?.value ?? false;

  @override
  void initState() {
    super.initState();
    _shift = Timer.periodic(widget.shiftEvery, (_) => setState(() => _step++));
    widget.keepBright?.addListener(_onKeepBright);
    _arm();
  }

  void _arm() {
    _idle?.cancel();
    _idle = Timer(widget.idle, () {
      if (!_keepBright && mounted) setState(() => _dim = true);
    });
  }

  void _onKeepBright() {
    if (_keepBright && _dim) setState(() => _dim = false);
    _arm();
  }

  void _wake() {
    setState(() => _dim = false);
    _arm();
  }

  @override
  void dispose() {
    _shift.cancel();
    _idle?.cancel();
    widget.keepBright?.removeListener(_onKeepBright);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) {
          if (!_dim) _arm(); // any touch counts as activity
        },
        child: Stack(fit: StackFit.expand, children: [
          Transform.translate(key: const Key('burn-in-shift'), offset: _path[_step % _path.length], child: widget.child),
          if (_dim)
            GestureDetector(
              key: const Key('burn-in-veil'),
              behavior: HitTestBehavior.opaque,
              onTapDown: (_) => _wake(),
              onPanDown: (_) => _wake(),
              child: const ColoredBox(color: Color(0x80000000)), // 50% black: dimmer pixels wear slower, the deck stays visible
            ),
        ]),
      );
}
