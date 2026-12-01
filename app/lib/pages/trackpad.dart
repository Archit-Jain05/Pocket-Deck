import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';

/// The phone as the laptop's touchpad, with Windows' gestures:
/// one finger moves, taps click (1 left, 2 right, 3 search, 4 notifications),
/// two fingers scroll or pinch to zoom, tap-then-drag drags, three fingers
/// slide through the window switcher (lifting picks) and four swipe between
/// desktops (up: Task View, down: desktop).
class TrackpadScreen extends StatefulWidget {
  const TrackpadScreen({super.key, required this.session});
  final Session session;

  @override
  State<TrackpadScreen> createState() => _TrackpadScreenState();
}

class _Finger {
  _Finger(this.start) : at = start;
  final Offset start;
  Offset at;
}

enum _Two { undecided, scroll, zoom }

class _TrackpadScreenState extends State<TrackpadScreen> {
  static const _speed = 1.6, _wheelPerPixel = 3.0, _zoomPerPixel = 2.0;
  static const _slop = 8.0; // further than this is a drag, not a tap
  static const _swipe = 60.0; // how far three or four fingers travel to count
  static const _nextWindow = 80.0; // further slide per window in the switcher
  static const _tapTime = Duration(milliseconds: 250);

  final _fingers = <int, _Finger>{};
  var _most = 0; // fingers at once in this touch
  var _moved = false, _holding = false, _swiped = false;
  var _swipeBy = Offset.zero; // how far three or four fingers have gone
  double? _switchedAt; // the switcher is open; where it last moved
  var _two = _Two.undecided;
  Timer? _tapTimer; // running while the touch could still be a tap
  Timer? _afterTap; // running while a new touch means "drag"
  Timer? _flush;
  var _move = Offset.zero, _wheel = Offset.zero; // not yet sent
  var _zoom = 0.0;

  void _send(String op, [int dx = 0, int dy = 0]) => widget.session.send(MouseCmd(op: op, dx: dx, dy: dy));

  void _keys(String combo) {
    buzz();
    widget.session.send(Keys(combo));
  }

  /// Moves are gathered for 8 ms, so the link isn't flooded; fractions carry over.
  void _queue() => _flush ??= Timer(const Duration(milliseconds: 8), _sendQueued);

  void _sendQueued() {
    _flush?.cancel();
    _flush = null;
    final m = Offset(_move.dx.truncateToDouble(), _move.dy.truncateToDouble());
    final w = Offset(_wheel.dx.truncateToDouble(), _wheel.dy.truncateToDouble());
    final z = _zoom.truncateToDouble();
    if (m != Offset.zero) _send('move', m.dx.toInt(), m.dy.toInt());
    if (w != Offset.zero) _send('scroll', w.dx.toInt(), w.dy.toInt());
    if (z != 0) _send('zoom', 0, z.toInt());
    _move -= m;
    _wheel -= w;
    _zoom -= z;
  }

  /// The distance between the two fingers.
  double _spread(Offset Function(_Finger) at) => (at(_fingers.values.first) - at(_fingers.values.last)).distance;

  Offset get _travel => _fingers.values.fold(Offset.zero, (sum, f) => sum + (f.at - f.start)) / _fingers.length.toDouble();

  void _down(PointerDownEvent e) {
    if (_fingers.isEmpty) {
      _most = 0;
      _moved = _swiped = false;
      _swipeBy = Offset.zero;
      _two = _Two.undecided;
      _tapTimer = Timer(_tapTime, () {});
    }
    _fingers[e.pointer] = _Finger(e.position);
    if (_fingers.length > _most) {
      _most = _fingers.length;
      _swipeBy = Offset.zero; // a late finger: it's a different gesture, measure afresh
      _endSwitch('switch_cancel');
    }
  }

  void _moveFinger(PointerMoveEvent e) {
    final finger = _fingers[e.pointer];
    if (finger == null) return;
    final spreadBefore = _most == 2 && _fingers.length == 2 ? _spread((f) => f.at) : 0.0;
    finger.at = e.position;
    if (!_moved && (e.position - finger.start).distance <= _slop) return;
    final first = !_moved;
    _moved = true;
    final delta = first ? e.position - finger.start : e.delta;
    if (_most == 1) {
      if (first && (_afterTap?.isActive ?? false)) {
        _holding = true;
        buzz();
        _send('down');
      }
      _move += delta * _speed;
    } else if (_most == 2) {
      if (_fingers.length < 2) return;
      if (_two == _Two.undecided) {
        // Fingers moving apart or together is a pinch; moving together is a scroll.
        final spreading = (_spread((f) => f.at) - _spread((f) => f.start)).abs();
        final travelling = _travel.distance;
        if (spreading > 24 && spreading > travelling * 1.5) {
          _two = _Two.zoom;
        } else if (travelling > 12) {
          _two = _Two.scroll;
        } else {
          return;
        }
      }
      if (_two == _Two.zoom) {
        _zoom += (_spread((f) => f.at) - spreadBefore) * _zoomPerPixel;
      } else {
        // Each finger reports its own movement: share it out. Content follows the fingers.
        final d = delta * (_wheelPerPixel / 2);
        _wheel += Offset(-d.dx, d.dy);
      }
    } else {
      if (_fingers.length == _most) _swipeBy = _travel;
      if (_most == 3 && _fingers.length == 3) _slideSwitcher();
      return;
    }
    _queue();
  }

  /// Three fingers sideways: the laptop's window switcher stays open while they
  /// slide, one window further for each stretch, in either direction.
  void _slideSwitcher() {
    final t = _swipeBy;
    final at = _switchedAt;
    if (at == null) {
      if (_swiped || t.dx.abs() < _swipe || t.dy.abs() > t.dx.abs()) return;
      _swiped = true;
      _switchedAt = t.dx;
      buzz();
      _send('switch', t.dx.sign.toInt());
      return;
    }
    var last = at;
    while ((t.dx - last).abs() >= _nextWindow) {
      final step = (t.dx - last).sign;
      last += step * _nextWindow;
      buzz();
      _send('switch', step.toInt());
    }
    _switchedAt = last;
  }

  void _endSwitch(String op) {
    if (_switchedAt == null) return;
    _switchedAt = null;
    _swiped = false;
    _send(op);
  }

  /// The other three and four finger swipes: one action per touch, decided as
  /// the first finger lifts, when the number of fingers is certain.
  void _swipeFingers() {
    if (_most < 3 || _swiped || _swipeBy.distance < _swipe) return;
    final t = _swipeBy;
    final vertical = t.dy.abs() > t.dx.abs();
    if (!vertical && _most == 3) return; // the switcher's job
    _swiped = true;
    if (vertical) {
      _keys(t.dy < 0 ? 'win+tab' : 'win+d');
    } else {
      _keys(t.dx < 0 ? 'ctrl+win+right' : 'ctrl+win+left');
    }
  }

  void _up(PointerEvent e) {
    if (!_fingers.containsKey(e.pointer)) return;
    if (_switchedAt != null) {
      _endSwitch('switch_end');
      _swiped = true;
    } else {
      _swipeFingers();
    }
    _fingers.remove(e.pointer);
    if (_fingers.isNotEmpty) return;
    _sendQueued();
    if (_holding) {
      _holding = false;
      _send('up');
    } else if (e is PointerUpEvent && !_moved && (_tapTimer?.isActive ?? false)) {
      _afterTap?.cancel();
      switch (_most) {
        case 1:
          buzz();
          _send('left');
          _afterTap = Timer(_tapTime, () {});
        case 2:
          buzz();
          _send('right');
        case 3:
          _keys('win+s');
        default:
          _keys('win+n');
      }
    }
    _tapTimer?.cancel();
  }

  @override
  void dispose() {
    if (_holding) _send('up');
    _endSwitch('switch_end');
    _tapTimer?.cancel();
    _afterTap?.cancel();
    _flush?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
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
                    child: Text(
                      'Tap: click · 2 fingers: right-click, scroll, pinch\n3 fingers: windows · 4 fingers: desktops · tap then drag',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodySmall!.copyWith(color: C.muted),
                    ),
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
        ),
      );
}
