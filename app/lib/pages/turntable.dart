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
/// cover, the player's name and the track. Tap the record to play or pause. On
/// a new track the arm lifts away, the old record slides off and the next one
/// is lowered on.
///
/// It is drawn in the widget's own units, [side] square, and scaled to fit.
class Turntable extends StatefulWidget {
  const Turntable({super.key, required this.session, required this.media});
  final Session session;
  final MediaState media;

  static const side = 252.0, ring = 85.6, armStart = 33.0, armEnd = 44.0;
  static const rim = 94.5; // the platter's outer edge
  static const centre = Offset(107, 122);

  @override
  State<Turntable> createState() => TurntableState();
}

class TurntableState extends State<Turntable> with SingleTickerProviderStateMixin {
  static const _rpm = 16.0; // calmer than a real 33⅓ on a small card
  static const _spinUp = 0.9, _spinDown = 1.8, _armTime = 0.8; // seconds
  static const _frame = Duration(milliseconds: 33), _slowly = Duration(seconds: 1);
  static const _artTries = 4;
  static const _swapTime = Duration(milliseconds: 1500);
  static const _coverWait = Duration(milliseconds: 800); // then change records without it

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

  /// A record change under way: [_leaving] is the old record's cover.
  late final _swap = AnimationController(vsync: this, duration: _swapTime);
  Uint8List? _leaving;
  var _waiting = false; // a new track, its cover not here yet
  Timer? _give;

  bool get _swapping => _swap.isAnimating;

  MediaState get m => widget.media;
  bool get _playing => m.state == 'playing';

  /// How far through the track, 0..1.
  double get progress => m.duration <= 0 ? 0 : (positionNow(m, widget.session.mediaAge.elapsed) / m.duration).clamp(0.0, 1.0);

  // The arm stays parked until the new record is down.
  double get _armGoal => _playing && !(_swapping && _swap.value < 0.86) ? Turntable.armStart + (Turntable.armEnd - Turntable.armStart) * progress : 0;

  @override
  void initState() {
    super.initState();
    // Already playing when the page appears: the arm is on the record.
    arm = _armGoal;
    _swap.addStatusListener((status) {
      if (!status.isCompleted) return;
      setState(() => _leaving = null);
      _run();
    });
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
      final changed = old.title.isNotEmpty && m.title.isNotEmpty && (old.title != m.title || old.artist != m.artist);
      if (changed && !_still) {
        // The record on the platter now is the one that leaves. The change
        // starts once the next cover is here, so both can be seen.
        _leaving = _art;
        _waiting = true;
        _give?.cancel();
        _give = Timer(_coverWait, () => _startSwap(clear: true));
        if (old.art == m.art) {
          _startSwap();
        } else {
          _fetchArt();
        }
      } else if (old.art != m.art) {
        _fetchArt();
      }
      _run();
    }
  }

  void _startSwap({bool clear = false}) {
    if (!_waiting || !mounted) return;
    _waiting = false;
    _give?.cancel();
    setState(() {
      if (clear) _art = artShown = null; // a blank record until the cover comes
    });
    _swap.forward(from: 0);
    _run();
  }

  @override
  void dispose() {
    _give?.cancel();
    _swap.dispose();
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
      if (_waiting) WidgetsBinding.instance.addPostFrameCallback((_) => _startSwap(clear: true));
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
        _startSwap();
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 500));
      if (!mounted || ask != _artAsk) return;
    }
  }

  /// Ticks at ~30 fps while something is moving, once a second while only the
  /// progress is, and not at all when paused and still.
  void _run() {
    final moving = !_still && (_playing || _speed > 0 || _swapping || arm != _armGoal);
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

  Widget _cover(Uint8List? art) => art == null
      ? const CustomPaint(painter: _Blank(), size: Size.infinite)
      : Image.memory(art, fit: BoxFit.cover, width: double.infinity, height: double.infinity, filterQuality: FilterQuality.medium, gaplessPlayback: true);

  /// One record: its picture and grooves, turning.
  Widget _disc(Uint8List? art) => RepaintBoundary(
        child: ValueListenableBuilder(
          valueListenable: _moved,
          builder: (context, _, disc) => Transform.rotate(angle: angle * math.pi / 180, child: disc),
          child: RepaintBoundary(
            child: Stack(fit: StackFit.expand, children: [
              ClipOval(child: _cover(art)),
              const CustomPaint(painter: _Grooves()),
            ]),
          ),
        ),
      );

  /// A record off the platter casts a shadow, deeper the higher it is.
  static Widget _lifted(double height, Widget disc) => DecoratedBox(
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [if (height > 0) BoxShadow(color: const Color(0xCC000000), blurRadius: 18 * height, offset: Offset(0, 12 * height))],
        ),
        child: disc,
      );

  /// The platter's record, or the two changing places: the old one is lifted
  /// and slides off to the left, then the new one is lowered on from above.
  Widget _records() => AnimatedBuilder(
        animation: _swap,
        builder: (context, _) {
          final t = _swap.value;
          final off = _swapping ? const Interval(0.22, 0.66, curve: Curves.easeInCubic).transform(t) : 0.0;
          final on = _swapping ? const Interval(0.5, 0.9, curve: Curves.easeOutCubic).transform(t) : 1.0;
          return Stack(fit: StackFit.expand, clipBehavior: Clip.none, children: [
            // Not yet lowered: the old one is still the record in its place.
            Opacity(
              key: const ValueKey('record-place'),
              opacity: _swapping ? Curves.easeOut.transform((on * 1.6).clamp(0.0, 1.0)) : 1,
              child: Transform.translate(
                offset: Offset(0, -56 * (1 - on)),
                child: Transform.scale(
                  scale: 1 + 0.16 * (1 - on),
                  child: KeyedSubtree(key: const ValueKey('record'), child: _lifted(1 - on, _disc(_waiting ? _leaving : _art))),
                ),
              ),
            ),
            if (_swapping && off < 1)
              Transform.translate(
                offset: Offset(-215 * off, -10 * math.sin(math.pi * off.clamp(0.0, 1.0))),
                child: Transform.scale(
                  scale: 1 + 0.06 * (off * 4).clamp(0.0, 1.0),
                  child: Opacity(
                    opacity: 1 - Curves.easeIn.transform(off),
                    child: KeyedSubtree(key: const ValueKey('record-out'), child: _lifted((off * 4).clamp(0.0, 1.0), _disc(_leaving))),
                  ),
                ),
              ),
          ]);
        },
      );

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
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17), // a leaving record goes under the card's edge
          child: Stack(children: [
          const Positioned.fill(child: CustomPaint(painter: _Base())),
          Positioned.fromRect(
            rect: Rect.fromCircle(center: Turntable.centre, radius: Turntable.rim + 2),
            // Redrawn at its angle each frame, not a picture rotated: turned dots shimmer.
            child: RepaintBoundary(child: CustomPaint(painter: _Strobe(() => angle, _moved))),
          ),
          Positioned.fromRect(rect: record, child: _records()),
          Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Top(this, repaint: _moved)))),
          // the small copy of the disc beside the arm
          Positioned(left: 225, top: 86, width: 14, height: 14, child: ClipOval(child: _cover(_waiting ? _leaving : _art))),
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
    _platter(canvas);
  }

  /// The platter's shadow. The machined rim and the mat turn with the record (see [_Strobe]).
  void _platter(Canvas canvas) {
    const c = Turntable.centre, rim = Turntable.rim;
    canvas.drawCircle(
        c,
        rim + 1.6,
        Paint()
          ..color = const Color(0xB0000000)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2));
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

/// The platter's plain metal rim. It turns with the record.
class _Strobe extends CustomPainter {
  _Strobe(this.angle, Listenable repaint) : super(repaint: repaint);
  final double Function() angle;

  @override
  void paint(Canvas canvas, Size size) {
    final unit = size.width / (2 * (Turntable.rim + 2));
    final c = size.center(Offset.zero);
    const rim = Turntable.rim;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(angle() * math.pi / 180);
    canvas.translate(-c.dx, -c.dy);
    // the metal, its bevel and the groove: all turn, so the light on it moves
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.scale(unit);
    canvas.translate(-Turntable.centre.dx, -Turntable.centre.dy);
    const centre = Turntable.centre;
    final all = Rect.fromCircle(center: centre, radius: rim);
    canvas.drawCircle(
        centre,
        rim,
        Paint()
          ..shader = const SweepGradient(
            colors: [Color(0xFF3A3C41), Color(0xFF17181B), Color(0xFF55575E), Color(0xFF1A1B1F), Color(0xFF45474D), Color(0xFF141518), Color(0xFF3A3C41)],
            stops: [0, 0.16, 0.36, 0.52, 0.68, 0.85, 1],
          ).createShader(all));
    canvas.drawCircle(centre, rim - 0.4, _line(const Color(0xFF9A9DA4), 0.8)); // the bevel
    // the grooves: two fine rings, and the notches cut round the edge like a deck's
    // strobe marks: few, wide and all alike, so turning shows without shimmer
    canvas.drawCircle(centre, rim - 8, _line(const Color(0xFF6C6F76), 0.7));
    canvas.drawCircle(centre, rim - 3, _line(const Color(0x66000000), 0.8));
    final notch = _line(const Color(0xFF0E0F11), 1.5)..strokeCap = StrokeCap.butt;
    const notches = 90;
    for (var i = 0; i < notches; i++) {
      final a = i * 2 * math.pi / notches, d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(centre + d * (rim - 7.2), centre + d * (rim - 4.2), notch);
    }
    // the mat the record sits on
    canvas.drawCircle(centre, Turntable.ring + 0.8, _fill(const Color(0xFF0B0B0D)));
    canvas.drawCircle(centre, Turntable.ring, _line(const Color(0x1AFFFFFF), 1.2));
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Strobe old) => false; // it repaints with the record
}

/// The vinyl's grooves and the label's ring, pressed into a record.
class _Grooves extends CustomPainter {
  const _Grooves();

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final unit = size.shortestSide / 168; // drawn for the widget's 84-unit radius
    for (var r = 31.0, i = 0; r <= 82; r += 2.5, i++) {
      canvas.drawCircle(c, r * unit, _line(i % 3 == 0 ? const Color(0x22FFFFFF) : const Color(0x2C000000), 0.6 * unit));
    }
    canvas.drawCircle(c, 83 * unit, _line(const Color(0x66000000), 2 * unit)); // the outer edge
    canvas.drawCircle(c, 28 * unit, _fill(const Color(0x1F000000)));
    canvas.drawCircle(c, 28 * unit, _line(const Color(0x70000000), 1.2 * unit));
  }

  @override
  bool shouldRepaint(_Grooves old) => false;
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

/// Over the disc: the still glare, the spindle with its lock, the progress ring
/// and the arm.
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

    _arm(canvas);
  }

  static const _pivot = Offset(215, 52);

  Paint _metal(Rect r, [List<Color> colours = const [Color(0xFF2A2C30), Color(0xFF8E9096), Color(0xFF3A3C41)]]) =>
      Paint()..shader = LinearGradient(colors: colours).createShader(r);

  Paint _dome(Offset c, double r, Color lit, Color shade) =>
      Paint()..shader = RadialGradient(center: const Alignment(-0.3, -0.4), colors: [lit, shade]).createShader(Rect.fromCircle(center: c, radius: r));

  void _arm(Canvas canvas) {
    const pivot = _pivot;
    // the mount: a raised plate, its ring, and a screw each side of the yoke
    canvas.drawCircle(pivot, 26, _dome(pivot, 26, const Color(0xFF3E4045), const Color(0xFF1C1D20)));
    canvas.drawCircle(pivot, 26, _line(const Color(0x33FFFFFF), 0.8));
    canvas.drawCircle(pivot, 19, _line(const Color(0xFF0B0C0E), 2.2));
    canvas.drawArc(Rect.fromCircle(center: pivot, radius: 22.5), -0.5, 2.3, false, _line(const Color(0xFF5A5C62), 2.4));
    for (final x in const [194.0, 229.0]) {
      final r = Rect.fromLTWH(x, 48.5, 7, 7);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(1.5)), _metal(r));
    }

    // the small lamp under the pin, glowing while the record plays
    const lamp = Offset(234, 70);
    final playing = deck.m.state == 'playing';
    final light = playing ? const Color(0xFF7CC4FF) : const Color(0xFF5A6B80);
    canvas.drawCircle(lamp, 5.2, _fill(const Color(0xFF0B0C0E)));
    if (playing) {
      for (final (radius, alpha, blur) in const [(8.0, 0.35, 6.0), (4.2, 0.85, 2.5)]) {
        canvas.drawCircle(
            lamp,
            radius,
            Paint()
              ..color = light.withValues(alpha: alpha)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur));
      }
    }
    canvas.drawCircle(lamp, 2.6, _fill(playing ? const Color(0xFFEAF6FF) : light));

    // the arm's rest: a post beside it with a cradle that holds the tube when parked
    final post = const Rect.fromLTWH(224, 119, 9, 13);
    canvas.drawRRect(RRect.fromRectAndRadius(post, const Radius.circular(2)), _metal(post));
    canvas.drawCircle(const Offset(228.5, 125.5), 2, _fill(const Color(0xFF0B0C0E)));
    canvas.drawRRect(_box(218, 123.5, 7, 4, 1), _fill(const Color(0xFF6A6C72)));
    for (final x in const [208.0, 218.6]) {
      canvas.drawRRect(_box(x, 119, 3.4, 13, 1.4), _fill(const Color(0xFF55575D)));
    }

    // counterweight, tube and headshell, swung about the pivot
    canvas.save();
    canvas.translate(pivot.dx, pivot.dy);
    canvas.rotate(deck.arm * math.pi / 180);
    canvas.translate(-pivot.dx, -pivot.dy);
    // the counterweight: a knurled cylinder on a short stem
    canvas.drawRRect(_box(213, 26, 4, 22, 1.5), _metal(const Rect.fromLTWH(213, 26, 4, 22)));
    const weight = Rect.fromLTWH(207.5, 9, 15, 21);
    canvas.drawRRect(RRect.fromRectAndRadius(weight, const Radius.circular(3)), _metal(weight));
    for (var y = 13.0; y <= 26; y += 3.2) {
      canvas.drawLine(Offset(208.5, y), Offset(221.5, y), _line(const Color(0x66000000), 0.9));
    }
    canvas.drawRRect(_box(209.5, 30, 11, 3.4, 1), _fill(const Color(0xFF1C1D20)));
    // the tube, with a collar by the pivot and one before the head
    const tube = Rect.fromLTWH(213.3, 52, 3.4, 164);
    canvas.drawRRect(RRect.fromRectAndRadius(tube, const Radius.circular(1.7)), _metal(tube, const [Color(0xFF5E6066), Color(0xFFE4E6EA), Color(0xFF7C7E84)]));
    for (final (y, h) in const [(66.0, 9.0), (204.0, 12.0)]) {
      final r = Rect.fromLTWH(211.6, y, 6.8, h);
      canvas.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(1.5)), _metal(r));
    }
    // the headshell, its finger lift, two screws and the cartridge's mark
    canvas.drawLine(const Offset(220, 221), const Offset(227, 217), _line(const Color(0xFFB9BBC0), 1.8));
    final head = Path()
      ..moveTo(210.5, 214)
      ..lineTo(219.5, 214)
      ..lineTo(224, 232)
      ..lineTo(211.5, 236)
      ..close();
    canvas.drawPath(head, _metal(const Rect.fromLTWH(210, 214, 15, 22), const [Color(0xFF9A9CA2), Color(0xFFE8EAEE), Color(0xFF85878D)]));
    canvas.drawPath(head, _line(const Color(0x80000000), 0.7));
    for (final y in const [218.5, 223.5]) {
      canvas.drawCircle(Offset(215.2, y), 1.2, _fill(const Color(0xFF2A2C30)));
    }
    canvas.drawPath(
      Path()
        ..moveTo(214, 227.5)
        ..lineTo(221, 229.5)
        ..lineTo(215.5, 233)
        ..close(),
      _fill(const Color(0xFFFFFFFF)),
    );
    canvas.restore();

    // the gimbal over the pivot
    canvas.drawCircle(pivot, 11, _dome(pivot, 11, const Color(0xFF6A6C72), const Color(0xFF24262A)));
    canvas.drawCircle(pivot, 11, _line(const Color(0xB0000000), 1));
    canvas.drawCircle(pivot, 4.5, _dome(pivot, 4.5, const Color(0xFFC8CACF), const Color(0xFF55575D)));
  }

  @override
  bool shouldRepaint(_Top old) => true;
}
