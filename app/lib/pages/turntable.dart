import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../playback.dart';
import '../protocol/msg.dart';
import '../session.dart';


const _ink = Color(0xFFEDEEF0), _muted = Color(0xFF969BA4);

/// The desktop's Pulse media card (Media.ini and Media.lua) without its
/// transport buttons: the cover as a picture disc spinning while music plays,
/// a progress ring around it, the tonearm swinging on, a small copy of the
/// cover, the player's name and the track. Tap the record to play or pause.
///
/// It is drawn in the widget's own units, [side] square, and scaled to fit.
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

  Uint8List? _art;
  String? artShown;
  var _artAsk = 0; // only the latest request counts

  MediaState get m => widget.media;
  bool get _playing => m.state == 'playing';

  /// How far through the track, 0..1.
  double get progress => m.duration <= 0 ? 0 : (positionNow(m, widget.session.mediaAge.elapsed) / m.duration).clamp(0.0, 1.0);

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
      if (_still) arm = _armGoal;
      if (old.art != m.art) _fetchArt();
      _run();
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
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

  Widget _cover() => _art == null
      ? const CustomPaint(painter: _Blank(), size: Size.infinite)
      : Image.memory(_art!, fit: BoxFit.cover, width: double.infinity, height: double.infinity, filterQuality: FilterQuality.medium, gaplessPlayback: true);

  Widget _text(String text, double left, double top, double width, double size, Color colour, [FontWeight? weight]) => Positioned(
        left: left,
        top: top,
        width: width,
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size, height: 1.25, color: colour, fontWeight: weight)),
      );

  @override
  Widget build(BuildContext context) {
    final record = Rect.fromCircle(center: Turntable.centre, radius: 84);
    return FittedBox(
      child: SizedBox.square(
        key: const ValueKey('turntable'),
        dimension: Turntable.side,
        child: Stack(children: [
          const Positioned.fill(child: CustomPaint(painter: _Base())),
          Positioned.fromRect(
            rect: record,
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
          Positioned(
            left: 14,
            top: 12,
            width: 13,
            height: 13,
            child: m.app == 'Spotify' ? const CustomPaint(painter: _SpotifyMark()) : const Icon(LucideIcons.audioLines, size: 13, color: _ink),
          ),
          _text(m.app, 31, 11, 112, 11, _ink, FontWeight.w600),
          _text(m.title, 20, 217, 212, 11.5, _ink),
          _text(m.artist, 20, 232, 212, 10, _muted),
          Positioned.fromRect(
            rect: record,
            child: Semantics(
              label: 'Record: tap to play or pause',
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => widget.session.send(const Media('playpause'))),
            ),
          ),
        ]),
      ),
    );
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
    final card = _box(0.6, 0.6, size.width - 1.2, size.height - 1.2, 17);
    canvas.drawRRect(card, _fill(const Color(0xD0000000)));
    canvas.drawRRect(card, _line(const Color(0xFF46484E), 1.2));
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

/// Spotify's mark, as the widget shows it: three arcs in a disc.
class _SpotifyMark extends CustomPainter {
  const _SpotifyMark();

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    canvas.drawCircle(size.center(Offset.zero), s / 2, _fill(_ink));
    for (final (top, inset, width) in const [(0.30, 0.20, 0.11), (0.48, 0.24, 0.09), (0.65, 0.28, 0.075)]) {
      canvas.drawPath(
        Path()
          ..moveTo(s * inset, s * (top + 0.02))
          ..quadraticBezierTo(s * 0.5, s * (top - 0.09), s * (1 - inset), s * (top + 0.06)),
        _line(const Color(0xFF000000), s * width),
      );
    }
  }

  @override
  bool shouldRepaint(_SpotifyMark old) => false;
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

/// Over the disc: the vinyl's grooves, the still glare, the spindle with its
/// lock, the progress ring and the arm.
class _Top extends CustomPainter {
  const _Top(this.deck, {required super.repaint});
  final TurntableState deck;

  @override
  void paint(Canvas canvas, Size size) {
    const c = Turntable.centre;
    // The grooves: they look the same at every angle, so they stay still.
    for (var r = 31.0, i = 0; r <= 82; r += 2.5, i++) {
      canvas.drawCircle(c, r, _line(i % 3 == 0 ? const Color(0x22FFFFFF) : const Color(0x2C000000), 0.6));
    }
    canvas.drawCircle(c, 83, _line(const Color(0x66000000), 2)); // the outer edge
    // the label's ring
    canvas.drawCircle(c, 28, _fill(const Color(0x1F000000)));
    canvas.drawCircle(c, 28, _line(const Color(0x70000000), 1.2));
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

    // the spindle and the lock around it
    canvas.drawCircle(c, 8, _fill(const Color(0xFF0A0A0C)));
    canvas.drawCircle(c, 8, _line(const Color(0x80FFFFFF), 0.8));
    canvas.drawCircle(c, 5, _line(const Color(0xFF3A3C42), 1.4));
    canvas.drawCircle(c, 2.4, _fill(const Color(0xFFD9DADD)));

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
