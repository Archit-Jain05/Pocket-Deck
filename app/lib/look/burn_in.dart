import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// OLED burn-in care for a screen that stays on: everything shifts by up to
/// 2 px in a slow circle once a minute, and after two minutes without a
/// touch [idleScreen] covers it under a 50% dark veil. The next touch only
/// brings the screen back (it never presses something that was hidden).
/// While [keepBright] is true (a game is on, or the screen is locked bright)
/// it never idles.
class BurnInGuard extends StatefulWidget {
  const BurnInGuard({
    super.key,
    required this.child,
    required this.idleScreen,
    this.keepBright,
    this.idle = const Duration(minutes: 2),
    this.shiftEvery = const Duration(minutes: 1),
  });

  final Widget child, idleScreen;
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
        onPointerDown: (_) => _dim ? _wake() : _arm(), // any touch counts as activity
        child: Stack(fit: StackFit.expand, children: [
          Transform.translate(key: const Key('burn-in-shift'), offset: _path[_step % _path.length], child: widget.child),
          if (_dim)
            // Opaque to touches, so the one that wakes it reaches nothing underneath.
            MetaData(
              behavior: HitTestBehavior.opaque,
              child: IgnorePointer(
                child: Stack(fit: StackFit.expand, children: [
                  ColoredBox(
                    color: const Color(0xFF000000),
                    child: Transform.translate(offset: _path[_step % _path.length], child: widget.idleScreen),
                  ),
                  // 50% black: dimmer pixels wear slower, the clock stays readable.
                  const ColoredBox(key: Key('burn-in-veil'), color: Color(0x80000000)),
                ]),
              ),
            ),
        ]),
      );
}
