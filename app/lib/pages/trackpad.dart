import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';

/// The phone as the laptop's touchpad: one finger moves, a tap clicks, two
/// fingers scroll (a two-finger tap right-clicks), and tap-then-drag holds
/// the button to drag things.
class TrackpadScreen extends StatefulWidget {
  const TrackpadScreen({super.key, required this.session});
  final Session session;

  @override
  State<TrackpadScreen> createState() => _TrackpadScreenState();
}

class _TrackpadScreenState extends State<TrackpadScreen> {
  static const _speed = 1.6, _wheelPerPixel = 3.0;
  static const _slop = 8.0; // further than this is a drag, not a tap
  static const _tapTime = Duration(milliseconds: 250);

  final _fingers = <int, Offset>{}; // where each finger went down
  var _most = 0; // fingers at once in this touch
  var _moved = false, _holding = false;
  Timer? _tapTimer; // running while the touch could still be a tap
  Timer? _afterTap; // running while a new touch means "drag"
  Timer? _flush;
  var _move = Offset.zero, _wheel = Offset.zero; // not yet sent

  void _send(String op, [int dx = 0, int dy = 0]) => widget.session.send(MouseCmd(op: op, dx: dx, dy: dy));

  /// Moves are gathered for 8 ms, so the link isn't flooded; fractions carry over.
  void _queue() => _flush ??= Timer(const Duration(milliseconds: 8), _sendQueued);

  void _sendQueued() {
    _flush?.cancel();
    _flush = null;
    final m = Offset(_move.dx.truncateToDouble(), _move.dy.truncateToDouble());
    final w = Offset(_wheel.dx.truncateToDouble(), _wheel.dy.truncateToDouble());
    if (m != Offset.zero) _send('move', m.dx.toInt(), m.dy.toInt());
    if (w != Offset.zero) _send('scroll', w.dx.toInt(), w.dy.toInt());
    _move -= m;
    _wheel -= w;
  }

  void _down(PointerDownEvent e) {
    if (_fingers.isEmpty) {
      _most = 0;
      _moved = false;
      _tapTimer = Timer(_tapTime, () {});
    }
    _fingers[e.pointer] = e.position;
    if (_fingers.length > _most) _most = _fingers.length;
  }

  void _moveFinger(PointerMoveEvent e) {
    final start = _fingers[e.pointer];
    if (start == null) return;
    if (!_moved && (e.position - start).distance <= _slop) return;
    final first = !_moved;
    _moved = true;
    final delta = first ? e.position - start : e.delta;
    if (_most == 1) {
      if (first && (_afterTap?.isActive ?? false)) {
        _holding = true;
        buzz();
        _send('down');
      }
      _move += delta * _speed;
    } else {
      // Each finger reports its own movement: share it out. Content follows the fingers.
      final d = delta * (_wheelPerPixel / _fingers.length);
      _wheel += Offset(-d.dx, d.dy);
    }
    _queue();
  }

  void _up(PointerEvent e) {
    if (_fingers.remove(e.pointer) == null || _fingers.isNotEmpty) return;
    _sendQueued();
    if (_holding) {
      _holding = false;
      _send('up');
    } else if (e is PointerUpEvent && !_moved && (_tapTimer?.isActive ?? false)) {
      buzz();
      _send(_most >= 2 ? 'right' : 'left');
      _afterTap?.cancel();
      if (_most == 1) _afterTap = Timer(_tapTime, () {});
    }
    _tapTimer?.cancel();
  }

  @override
  void dispose() {
    if (_holding) _send('up');
    _tapTimer?.cancel();
    _afterTap?.cancel();
    _flush?.cancel();
    super.dispose();
  }

  Widget _button(String label, String op) => Expanded(
        child: Glass(
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                buzz();
                _send(op);
              },
              child: SizedBox(height: 56, child: Center(child: Text(label))),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(children: [
              Expanded(
                child: Stack(fit: StackFit.expand, children: [
                  Listener(
                    key: const Key('pad'),
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _down,
                    onPointerMove: _moveFinger,
                    onPointerUp: _up,
                    onPointerCancel: _up,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: C.surface.withValues(alpha: 0.5),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: C.edge, width: 1.5),
                      ),
                      child: Center(
                        child: Text('Move · tap to click · two fingers to scroll · tap then drag', style: Theme.of(context).textTheme.bodySmall!.copyWith(color: C.muted)),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 8,
                    right: 8,
                    child: IconButton(tooltip: 'Close trackpad', icon: const Icon(LucideIcons.x, color: C.muted), onPressed: () => Navigator.pop(context)),
                  ),
                ]),
              ),
              const SizedBox(height: 16),
              Row(spacing: 16, children: [_button('Left', 'left'), _button('Right', 'right')]),
            ]),
          ),
        ),
      );
}
