import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';

/// The phone as the laptop's touchpad, with Windows' gestures:
/// one finger moves, taps click (1 left, 2 right, 3 search, 4 notifications),
/// two fingers scroll or pinch to zoom, tap-then-drag drags, three fingers
/// slide through the window switcher (lifting picks) and four swipe between
/// desktops (up: Task View, down: desktop). The pointer speeds up with the
/// finger, and a flicked scroll glides on.
class TrackpadScreen extends StatefulWidget {
  const TrackpadScreen({super.key, required this.session});
  final Session session;

  @override
  State<TrackpadScreen> createState() => _TrackpadScreenState();
}

class _Finger {
  _Finger(this.start, this.moved) : at = start;
  final Offset start;
  Offset at;
  Duration moved; // when it last counted as moving
}

enum _Two { undecided, scroll, zoom }

class _TrackpadScreenState extends State<TrackpadScreen> {
  static const _wheelPerPixel = 4.0, _zoomPerPixel = 2.0; // wheel units; 120 is a notch
  static const _friction = 0.94; // of a glide's speed kept each frame
  static const _flick = 1.0, _still = 0.1; // wheel units per ms: to start gliding, to stop
  static const _slop = 6.0; // further than this is a drag, not a tap

  /// Pixels per finger pixel at the usual speed: slow is precise, quick crosses the screen.
  static double _gain(double perMs) => 1.5 + math.min(perMs, 2.0) * 1.75;
  static const _swipe = 60.0; // how far three or four fingers travel to count
  static const _nextWindow = 80.0; // further slide per window in the switcher
  static const _tapTime = Duration(milliseconds: 250);
  static const _dragWindow = Duration(milliseconds: 180); // back within this: the press goes on

  final _fingers = <int, _Finger>{};
  var _most = 0; // fingers at once in this touch
  var _moved = false, _swiped = false;
  var _holding = false; // this touch is carrying on a tap's press (a drag, or a double tap)
  var _swipeBy = Offset.zero; // how far three or four fingers have gone
  double? _switchedAt; // the switcher is open; where it last moved
  var _two = _Two.undecided;
  Timer? _tapTimer; // running while the touch could still be a tap
  Timer? _release; // a tap's press, not yet let go: a touch now carries it on
  Timer? _flush;
  Timer? _coast; // running while a flicked scroll glides
  var _glide = Offset.zero; // the scroll's speed, wheel units per ms
  var _scrolled = Duration.zero; // when it last moved
  var _rails = const Offset(1, 1); // a straight scroll stays on its axis
  var _caught = false; // this touch stopped a glide: not a tap

  double get _speed => widget.session.store.trackpadSpeed.value;
  var _move = Offset.zero, _wheel = Offset.zero; // not yet sent
  var _zoom = 0.0;

  void _send(String op, [int dx = 0, int dy = 0]) => widget.session.send(MouseCmd(op: op, dx: dx, dy: dy));

  void _keys(String combo) {
    buzz();
    widget.session.send(Keys(combo));
  }

  /// Lets go of a press, whether a tap's or a drag's.
  void _letGo() {
    if (!_holding && !(_release?.isActive ?? false)) return;
    _release?.cancel();
    _holding = false;
    _sendQueued();
    _send('up');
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
      _glide = Offset.zero;
      _caught = _coast != null;
      _stopCoast();
      _tapTimer = Timer(_tapTime, () {});
      if (_release?.isActive ?? false) {
        _release!.cancel();
        _holding = true;
      }
    }
    _fingers[e.pointer] = _Finger(e.position, e.timeStamp);
    if (_fingers.length > _most) {
      _most = _fingers.length;
      _swipeBy = Offset.zero; // a late finger: it's a different gesture, measure afresh
      _endSwitch('switch_cancel');
      if (_most > 1) _letGo(); // another gesture altogether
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
    var ms = (e.timeStamp - finger.moved).inMicroseconds / 1000;
    if (ms <= 0) ms = 8;
    finger.moved = e.timeStamp;
    if (_most == 1) {
      if (first && _holding) buzz(); // the drag is on
      _move += delta * (_gain(delta.distance / ms) * _speed);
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
          final t = _travel;
          _rails = t.dy.abs() > t.dx.abs() * 2
              ? const Offset(0, 1)
              : t.dx.abs() > t.dy.abs() * 2
                  ? const Offset(1, 0)
                  : const Offset(1, 1);
        } else {
          return;
        }
      }
      if (_two == _Two.zoom) {
        _zoom += (_spread((f) => f.at) - spreadBefore) * _zoomPerPixel;
      } else {
        // Content follows the fingers.
        final units = Offset(-delta.dx * _rails.dx, delta.dy * _rails.dy) * (_wheelPerPixel * _speed);
        _wheel += units / 2; // each finger reports its own movement: share it out
        _glide = (_glide + units / ms) / 2;
        _scrolled = e.timeStamp;
      }
    } else {
      if (_fingers.length == _most) _swipeBy = _travel;
      if (_most == 3 && _fingers.length == 3) _slideSwitcher();
      return;
    }
    _queue();
  }

  /// Fingers lifted while still moving: the scroll carries on, slowing down.
  void _startCoast(Duration lifted) {
    if (lifted - _scrolled > const Duration(milliseconds: 60) || _glide.distance < _flick) return;
    _coast = Timer.periodic(const Duration(milliseconds: 16), (_) {
      _glide *= _friction;
      if (_glide.distance < _still) return _stopCoast();
      _wheel += _glide * 16;
      _queue();
    });
  }

  void _stopCoast() {
    _coast?.cancel();
    _coast = null;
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
    if (e is PointerUpEvent && _two == _Two.scroll && _most == 2 && _fingers.length == 2) _startCoast(e.timeStamp);
    _fingers.remove(e.pointer);
    if (_fingers.isNotEmpty) return;
    _sendQueued();
    final tapped = e is PointerUpEvent && !_moved && !_caught && (_tapTimer?.isActive ?? false);
    if (_holding) {
      _letGo();
      if (tapped && _most == 1) {
        buzz();
        _send('left'); // the second tap of a double click
      }
    } else if (tapped) {
      switch (_most) {
        case 1:
          // As on a laptop: press now, let go shortly after, so that touching
          // again drags with this same press (a second one would double-click).
          buzz();
          _send('down');
          _release = Timer(_dragWindow, () => _send('up'));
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
    _letGo();
    _endSwitch('switch_end');
    _tapTimer?.cancel();
    _flush?.cancel();
    _stopCoast();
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
                left: 8,
                width: 240,
                child: Row(children: [
                  const Padding(padding: EdgeInsets.only(left: 8), child: Icon(LucideIcons.gauge, size: 20, color: C.muted)),
                  Expanded(
                    child: ValueListenableBuilder(
                      valueListenable: widget.session.store.trackpadSpeed,
                      builder: (context, speed, _) => Slider(
                        value: speed,
                        min: 0.5,
                        max: 2.5,
                        divisions: 8,
                        label: 'Speed ${speed}x',
                        onChangeStart: (_) => buzz(),
                        onChanged: (v) => widget.session.store.trackpadSpeed.value = v,
                        onChangeEnd: (_) => widget.session.store.save(),
                      ),
                    ),
                  ),
                ]),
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
