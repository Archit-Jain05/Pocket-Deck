import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../playback.dart';
import '../protocol/msg.dart';
import '../session.dart';

const _ink = Color(0xFFEDEEF0), _muted = Color(0xFF969BA4);

/// The laptop's media card, after the desktop's Pulse widget (Media.ini and
/// Media.lua): the cover as a picture disc spinning while music plays, a thin
/// progress ring around it, the tonearm swinging on, and the track under it.
/// Tap the record to play or pause; tap or drag the ring to seek.
///
/// It is drawn in the widget's own units ([side] square) and scaled to fit.
class Turntable extends StatefulWidget {
  const Turntable({super.key, required this.session, required this.media});
  final Session session;
  final MediaState media;

  static const side = 252.0, ring = 89.0, armStart = 33.0, armEnd = 44.0;
  static const centre = Offset(107, 122);

  @override
  State<Turntable> createState() => TurntableState();
}

class TurntableState extends State<Turntable> {
  static const _rpm = 16.0; // calmer than a real 33⅓ on a small card
  static const _spinUp = 0.9, _spinDown = 1.8, _armTime = 0.8; // seconds
  static const _frame = Duration(milliseconds: 33), _slowly = Duration(seconds: 1);
  static const _artTries = 4;

  /// Redraws the disc, the ring and the arm without rebuilding the card.
  final _moved = ValueNotifier(0);

  /// The disc's turn in degrees, its speed (0..1) and the arm's angle.
  double angle = 0, arm = 0;
  var _speed = 0.0;
  Timer? _timer;
  Duration? _every;
  var _still = false; // the phone asks for no animation

  double? _held; // seconds: where the finger is, or was until the laptop answers
  var _seeking = false;
  Timer? _letGo;

  Uint8List? _art;
  String? artShown;
  var _artAsk = 0; // only the latest request counts

  MediaState get m => widget.media;
  bool get _playing => m.state == 'playing';

  /// How far through the track, 0..1.
  double get progress {
    if (m.duration <= 0) return 0;
    return ((_held ?? positionNow(m, widget.session.mediaAge.elapsed)) / m.duration).clamp(0.0, 1.0);
  }

  double get _armGoal => _playing ? Turntable.armStart + (Turntable.armEnd - Turntable.armStart) * progress : 0;

  @override
  void initState() {
    super.initState();
    // Already playing when the page appears: the arm is on the record.
    arm = _armGoal;
    _fetchArt();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) arm = _armGoal;
    _run();
  }

  @override
  void didUpdateWidget(Turntable oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.media;
    if (!identical(old, m)) {
      // The laptop has spoken: a seek that was waiting for it is over.
      if (!_seeking) _release();
      if (_still) arm = _armGoal;
      if (old.art != m.art) _fetchArt();
      _run();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _letGo?.cancel();
    _moved.dispose();
    super.dispose();
  }

  /// The cover for this track. The last one stays up until it arrives.
  Future<void> _fetchArt() async {
    final ask = ++_artAsk;
    final key = m.art;
    if (key == null) {
      _art = artShown = null;
      return;
    }
    for (var i = 0; i < _artTries; i++) {
      final bytes = await widget.session.icon(key);
      if (!mounted || ask != _artAsk) return;
      if (bytes != null) {
        setState(() {
          _art = bytes;
          artShown = key;
        });
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted || ask != _artAsk) return;
    }
  }

  /// Ticks at ~30 fps while something is moving, once a second while only the
  /// progress is, and not at all when paused and still.
  void _run() {
    final moving = !_still && (_playing || _speed > 0 || arm != _armGoal);
    final every = moving ? _frame : (_playing ? _slowly : null);
    if (every == _every) return;
    _timer?.cancel();
    _every = every;
    _timer = every == null ? null : Timer.periodic(every, (_) => _tick(every));
  }

  void _tick(Duration passed) {
    final dt = passed.inMicroseconds / 1e6;
    if (_still) {
      arm = _armGoal;
    } else {
      _speed = _playing ? math.min(1, _speed + dt / _spinUp) : math.max(0, _speed - dt / _spinDown);
      angle = (angle + _speed * _rpm * 6 * dt) % 360;
      final goal = _armGoal, step = Turntable.armEnd * dt / _armTime;
      arm = (goal - arm).abs() <= step ? goal : arm + (goal > arm ? step : -step);
    }
    _moved.value++;
    _run();
  }

  // ---- seeking round the ring

  bool get _canSeek => m.canSeek && m.duration > 0;

  /// Seconds for a touch at [at] in the record's square: its angle from the top.
  double _secondsAt(Offset at) {
    final v = at - const Offset(_touch / 2, _touch / 2);
    final turn = (math.atan2(v.dx, -v.dy) / (2 * math.pi)) % 1;
    return turn * m.duration;
  }

  void _drag(Offset at) {
    _letGo?.cancel();
    var to = _secondsAt(at);
    // Dragging past the top stops at the end it came from instead of jumping across.
    final was = _held;
    if (_seeking && was != null && (to - was).abs() > m.duration / 2) to = was > m.duration / 2 ? m.duration : 0;
    setState(() {
      _seeking = true;
      _held = to;
    });
    _moved.value++;
  }

  void _drop() {
    final to = _held;
    _seeking = false;
    if (to == null) return;
    widget.session.send(MediaSeek(to));
    // An app that ignores the seek says nothing: show where it really is again.
    _letGo = Timer(const Duration(seconds: 3), () {
      setState(_release);
      _moved.value++;
    });
    setState(() {});
  }

  void _release() {
    _letGo?.cancel();
    _letGo = null;
    _held = null;
  }

  // ---- the card

  static const _touch = 200.0; // the record's touch square, ring included
  static const _ringFrom = 76.0; // nearer the centre than this is the record itself

  void _key(String op) => widget.session.send(Media(op));

  Widget _cover() => _art == null
      ? const CustomPaint(painter: _Blank(), size: Size.infinite)
      : Image.memory(_art!, fit: BoxFit.cover, width: double.infinity, height: double.infinity, filterQuality: FilterQuality.medium, gaplessPlayback: true);

  Widget _button(String label, IconData icon, Offset at, String op, {bool filled = false}) => Positioned(
        left: at.dx - 16,
        top: at.dy - 16,
        width: 32,
        height: 32,
        child: Semantics(
          label: label,
          button: true,
          child: InkResponse(
            radius: 16,
            onTap: () => _key(op),
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(shape: BoxShape.circle, color: filled ? const Color(0xFF4A4A4E) : Colors.transparent),
                child: SizedBox.square(dimension: 21, child: Icon(icon, size: 11, color: _ink)),
              ),
            ),
          ),
        ),
      );

  Widget _text(String text, double top, double size, Color color) => Positioned(
        left: 42,
        top: top,
        width: 134,
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size, height: 1.2, color: color)),
      );

  @override
  Widget build(BuildContext context) => FittedBox(
        child: SizedBox.square(
          key: const ValueKey('card'),
          dimension: Turntable.side,
          child: Stack(children: [
            const Positioned.fill(child: CustomPaint(painter: _Base())),
            Positioned(
              left: Turntable.centre.dx - 84,
              top: Turntable.centre.dy - 84,
              width: 168,
              height: 168,
              child: RepaintBoundary(
                child: ValueListenableBuilder(
                  valueListenable: _moved,
                  builder: (context, _, disc) => Transform.rotate(angle: angle * math.pi / 180, child: disc),
                  child: RepaintBoundary(child: ClipOval(child: _cover())),
                ),
              ),
            ),
            Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Top(this, repaint: _moved)))),
            // the small copy of the disc beside the arm
            Positioned(left: 225, top: 86, width: 14, height: 14, child: ClipOval(child: _cover())),
            // the player, where the widget puts its logo and name
            const Positioned(left: 14, top: 12, child: Icon(LucideIcons.audioLines, size: 13, color: _ink)),
            Positioned(
              left: 31,
              top: 11,
              width: 112,
              child: Text(m.app, maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 11, height: 1.3, fontWeight: FontWeight.w600, color: _ink)),
            ),
            Positioned(
              left: Turntable.centre.dx - _touch / 2,
              top: Turntable.centre.dy - _touch / 2,
              width: _touch,
              height: _touch,
              child: _Record(
                onRing: (at) => _canSeek && _onRing(at),
                onTap: (at) {
                  if ((at - const Offset(_touch / 2, _touch / 2)).distance < _ringFrom) _key('playpause');
                },
                onDrag: _drag,
                onDrop: _drop,
              ),
            ),
            if (_seeking && _held != null)
              Positioned(
                left: Turntable.centre.dx - 48,
                top: Turntable.centre.dy - 12,
                width: 96,
                height: 24,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: const Color(0xDD000000), borderRadius: BorderRadius.circular(12)),
                    child: Center(
                      child: Text('${clock(_held!)} / ${clock(m.duration)}', textScaler: TextScaler.noScaling, style: mono(const TextStyle(fontSize: 11, color: _ink))),
                    ),
                  ),
                ),
              ),
            _text(m.title, 217, 11.3, _ink),
            _text(m.artist, 232, 10, _muted),
            _button(_playing ? 'Pause' : 'Play', _playing ? LucideIcons.pause : LucideIcons.play, const Offset(24, 230), 'playpause', filled: true),
            _button('Previous', LucideIcons.rewind, const Offset(190, 230), 'prev'),
            _button('Next', LucideIcons.fastForward, const Offset(235, 230), 'next'),
          ]),
        ),
      );

  static bool _onRing(Offset at) {
    final r = (at - const Offset(_touch / 2, _touch / 2)).distance;
    return r >= _ringFrom && r <= _touch / 2;
  }
}

/// The record's touches: a tap on it, or a drag that starts on the ring. The
/// ring claims its drag at once, so the pages don't swipe away under it.
class _Record extends StatelessWidget {
  const _Record({required this.onRing, required this.onTap, required this.onDrag, required this.onDrop});
  final bool Function(Offset) onRing;
  final void Function(Offset) onTap, onDrag;
  final VoidCallback onDrop;

  @override
  Widget build(BuildContext context) => Semantics(
        label: 'Record: tap to play or pause, drag the ring to seek',
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            _RingDrag: GestureRecognizerFactoryWithHandlers<_RingDrag>(
              () => _RingDrag(),
              (r) => r
                ..onRing = onRing
                ..onStart = ((d) => onDrag(d.localPosition))
                ..onUpdate = ((d) => onDrag(d.localPosition))
                ..onEnd = ((_) => onDrop())
                ..onCancel = onDrop,
            ),
            TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
              () => TapGestureRecognizer(),
              (r) => r.onTapUp = (d) => onTap(d.localPosition),
            ),
          },
        ),
      );
}

class _RingDrag extends PanGestureRecognizer {
  bool Function(Offset) onRing = (_) => false;

  @override
  bool isPointerAllowed(PointerEvent event) => event is PointerDownEvent && onRing(event.localPosition) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

Paint _fill(Color c) => Paint()
  ..color = c
  ..isAntiAlias = true;

Paint _line(Color c, double width) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..isAntiAlias = true;

RRect _box(double x, double y, double w, double h, double r) => RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

/// What never moves under the disc: the black glass card, the toggle and knob,
/// and the platter.
class _Base extends CustomPainter {
  const _Base();

  @override
  void paint(Canvas canvas, Size size) {
    final card = _box(0.5, 0.5, size.width - 1, size.height - 1, 17);
    canvas.drawRRect(card, _fill(const Color(0xD0000000)));
    canvas.drawRRect(card, _line(const Color(0xFF46484E), 1));
    canvas.drawRRect(_box(158, 11, 9, 14, 3), _fill(const Color(0xFF424246)));
    canvas.drawCircle(const Offset(162.5, 15.5), 2.6, _fill(const Color(0xFFB4B6BC)));
    const knob = Offset(183, 18);
    canvas.drawCircle(knob, 10.5, Paint()..shader = const RadialGradient(colors: [Color(0xFF96989E), Color(0xFF5C5E64)]).createShader(Rect.fromCircle(center: knob, radius: 10.5)));
    canvas.drawCircle(knob, 10.5, _line(const Color(0x5A000000), 1));
    canvas.drawCircle(knob, 2.4, _fill(const Color(0xDCF5F6F8)));
    canvas.drawCircle(Turntable.centre, 92, _fill(const Color(0xFF0E0E10)));
    canvas.drawCircle(Turntable.centre, 92, _line(const Color(0x0EFFFFFF), 1));
    canvas.drawCircle(Turntable.centre, Turntable.ring, _line(const Color(0x1AFFFFFF), 1.2));
  }

  @override
  bool shouldRepaint(_Base old) => false;
}

/// The plain record shown without a cover.
class _Blank extends CustomPainter {
  const _Blank();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas.drawCircle(c, r, _fill(const Color(0xFF0C0C0E)));
    canvas.drawCircle(c, r * 0.4, _line(const Color(0xFF050506), 1.5));
    canvas.drawCircle(c, r * 0.03, _fill(const Color(0xFF8C8E92)));
  }

  @override
  bool shouldRepaint(_Blank old) => false;
}

/// Over the disc: the still glare, the progress ring and its dot, the arm.
class _Top extends CustomPainter {
  const _Top(this.deck, {required super.repaint});
  final TurntableState deck;

  @override
  void paint(Canvas canvas, Size size) {
    const c = Turntable.centre;
    canvas.drawCircle(
      c,
      84,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topRight,
          end: Alignment.bottomLeft,
          colors: [Color(0x00FFFFFF), Color(0x16FFFFFF), Color(0x00FFFFFF), Color(0x0CFFFFFF), Color(0x00FFFFFF)],
          stops: [0, 0.4, 0.5, 0.64, 1],
        ).createShader(Rect.fromCircle(center: c, radius: 84)),
    );

    if (deck.m.title.isNotEmpty) {
      const white = Color(0xEBFFFFFF);
      final sweep = deck.progress * 2 * math.pi;
      canvas.drawArc(Rect.fromCircle(center: c, radius: Turntable.ring), -math.pi / 2, sweep, false, _line(white, 1.6));
      canvas.drawCircle(c + Offset(math.sin(sweep), -math.cos(sweep)) * Turntable.ring, 2.4, _fill(white));
    }

    // the arm's round base and lift lever
    const pivot = Offset(215, 52);
    canvas.drawCircle(pivot, 25, _fill(const Color(0xFF3C3C40)));
    canvas.drawCircle(pivot, 25, _line(const Color(0x50000000), 1));
    canvas.drawCircle(pivot, 14, _fill(const Color(0xFF505055)));
    canvas.drawCircle(const Offset(234, 62), 3, _fill(const Color(0xFF96989E)));
    canvas.drawRRect(_box(199, 124, 10, 4, 1.5), _fill(const Color(0xFF606064)));
    canvas.drawRRect(_box(207, 119, 2.2, 12, 1), _fill(const Color(0xFF787A7E)));

    // counterweight, tube and headshell, swung about the pivot
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(deck.arm * math.pi / 180);
    canvas.translate(-pivot.dx, -pivot.dy);
    canvas.drawRRect(_box(209, 14, 12, 22, 3), _fill(const Color(0xFF48484C)));
    canvas.drawRRect(_box(213.6, 52, 2.8, 166, 1.4), _fill(const Color(0xFFB0B2B8)));
    canvas.drawPath(
      Path()
        ..moveTo(211, 216)
        ..lineTo(219, 216)
        ..lineTo(223, 232)
        ..lineTo(212, 235)
        ..close(),
      _fill(const Color(0xFFCED0D4)),
    );
    canvas.restore();
    canvas.drawCircle(pivot, 8, Paint()..shader = const RadialGradient(colors: [Color(0xFFA0A2A8), Color(0xFF686A70)]).createShader(Rect.fromCircle(center: pivot, radius: 8)));
  }

  @override
  bool shouldRepaint(_Top old) => true;
}
