import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../playback.dart';
import '../protocol/msg.dart';
import '../session.dart';

const _ink = Color(0xFFEDEEF0);

/// Now playing as a cassette hanging from its own tape, the turntable's
/// alternative. Two strands pulled out of its head edge run up off the top of
/// the card; another is wound across its face and spills out of the bottom
/// with a loose loop from its corner. While music plays the cassette sways,
/// the strands ripple and twist, the hubs turn, and the tape winds from one
/// spool to the other, so the spools show the progress. Tap it to play or
/// pause. A new track drops the old tape out of the bottom, and the next one
/// falls in from the top as its tape pays out, bouncing as the tape catches it.
///
/// The cassette is drawn from a real one (100 × 64 mm), upside down as it
/// hangs: the head edge with its capstan holes at the top, the label with the
/// cover printed on it, a strip of masking tape with the title written in
/// marker, and the window onto the hubs and the tape.
///
/// Drawn in the widget's own units, [side] square like the turntable, and
/// scaled to fit.
class Cassette extends StatefulWidget {
  const Cassette({super.key, required this.session, required this.media});
  final Session session;
  final MediaState media;

  static const side = 252.0;

  /// The tape in its own units (1 mm = 2), and where it hangs from: the
  /// middle of its head edge, at [hang] on the card, drawn at [scale].
  static const size = Size(200, 128);
  static const pivot = Offset(100, 0), hang = Offset(126, 80);
  static const scale = 0.84;

  /// The hubs' centres (42.5 mm apart, as on every cassette), the bare core
  /// and a full spool's radius.
  static const hubs = [Offset(57.7, 70), Offset(142.3, 70)];
  static const core = 11.0, full = 40.0;
  static const hole = 13.0; // the label's round openings over the hubs

  static final label = RRect.fromLTRBR(7, 30, 193, 119, const Radius.circular(3));

  /// The window: a slot from hub to hub with round ends over them.
  static final window = RRect.fromLTRBR(hubs[0].dx - hole, hubs[0].dy - hole, hubs[1].dx + hole, hubs[1].dy + hole, const Radius.circular(hole));
  static const clear = Rect.fromLTRB(82, 61, 118, 79); // the clear strip with the scale

  /// The two spools' radii at [progress] (0..1): the tape keeps its area as it moves across.
  static (double, double) spools(double progress) {
    double r(double share) => math.sqrt(core * core + share * (full * full - core * core));
    final p = progress.clamp(0.0, 1.0);
    return (r(1 - p), r(p));
  }

  @override
  State<Cassette> createState() => CassetteState();
}

class CassetteState extends State<Cassette> with SingleTickerProviderStateMixin {
  /// The tape's speed past the heads, in the tape's units a second: a bare
  /// core then turns half a turn a second, a full spool much more slowly.
  static const _tapeSpeed = Cassette.core * math.pi;
  static const _spinUp = 0.5, _spinDown = 0.7; // seconds, the hubs
  static const _swayUp = 1.2, _swayDown = 3.0; // seconds, the hanging
  static const _frame = Duration(milliseconds: 33), _slowly = Duration(seconds: 1);
  static const _artTries = 4;
  static const _swapTime = Duration(milliseconds: 1700);
  static const _coverWait = Duration(milliseconds: 800); // then change tapes without it

  /// Redraws the scene without rebuilding the card.
  final _moved = ValueNotifier(0);

  /// Seconds the scene has run; how lively the hanging is (0 still, 1
  /// playing); the hubs' turns in radians.
  double t = 0, energy = 0, leftTurn = 0, rightTurn = 0;
  var _speed = 0.0;
  Timer? _timer;
  Duration? _every;
  var _still = false; // the phone asks for no animation

  Uint8List? _art;
  String? artShown;
  var _artAsk = 0; // only the latest request counts

  /// A tape change under way: the old tape, its cover and how far it had got.
  late final _swap = AnimationController(vsync: this, duration: _swapTime);
  Uint8List? _leavingArt;
  MediaState? _leaving;
  double leavingProgress = 0;
  var _waiting = false; // a new track, its cover not here yet
  Timer? _give;

  bool get _swapping => _swap.isAnimating;

  MediaState get m => widget.media;
  bool get _playing => m.state == 'playing';

  /// How far through the track, 0..1.
  double get progress => m.duration <= 0 ? 0 : (positionNow(m, widget.session.mediaAge.elapsed) / m.duration).clamp(0.0, 1.0);

  /// The cassette's swing, in radians: two slow swings laid over each other.
  double get sway => energy * (2.4 * math.sin(2 * math.pi * t / 3.4) + 0.7 * math.sin(2 * math.pi * t / 1.7 + 1)) * math.pi / 180;

  /// The incoming tape's height above its place: it falls in and bounces as its tape catches it.
  double get dropIn {
    if (!_swapping || _waiting) return 0;
    final into = const Interval(_dropFrom, 1.0).transform(_swap.value);
    return -250 * (1 - const ElasticOutCurve(0.55).transform(into));
  }
  static const _dropFrom = 0.32; // of the change: the next tape starts falling

  /// The leaving tape's fall, and its tumble.
  double get fallOut => 330 * Curves.easeInQuad.transform(const Interval(0, 0.5).transform(_swap.value));
  double get tumble => 0.35 * Curves.easeIn.transform(const Interval(0, 0.5).transform(_swap.value));

  /// A point on the hanging tape, in its own units, on the card.
  Offset onCard(Offset local) {
    final a = sway;
    final d = (local - Cassette.pivot) * Cassette.scale;
    return Cassette.hang + Offset(0, dropIn) + Offset(d.dx * math.cos(a) - d.dy * math.sin(a), d.dx * math.sin(a) + d.dy * math.cos(a));
  }

  @override
  void initState() {
    super.initState();
    _swap.addStatusListener((status) {
      if (!status.isCompleted) return;
      setState(() => _leaving = _leavingArt = null);
      _run();
    });
    _fetchArt();
    // It drops in on its tape when it first shows.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_still && !_swapping) {
        _swap.forward(from: _dropFrom);
        _run();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still) energy = 0;
    _run();
  }

  @override
  void didUpdateWidget(Cassette oldWidget) {
    super.didUpdateWidget(oldWidget);
    final old = oldWidget.media;
    if (identical(old, m)) return;
    final changed = old.title.isNotEmpty && m.title.isNotEmpty && (old.title != m.title || old.artist != m.artist);
    if (changed && !_still) {
      // The tape hanging now is the one that drops; the change starts once
      // the next cover is here, so both can be seen.
      _leaving = old;
      _leavingArt = _art;
      leavingProgress = old.duration <= 0 ? 0 : (old.position / old.duration).clamp(0.0, 1.0);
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

  void _startSwap({bool clear = false}) {
    if (!_waiting || !mounted) return;
    _waiting = false;
    _give?.cancel();
    setState(() {
      if (clear) _art = artShown = null; // a plain label until the cover comes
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

  /// Ticks at ~30 fps while anything moves, once a second while only the
  /// spools change (no animation asked for), and not at all when it's still.
  void _run() {
    final moving = !_still && (_playing || _speed > 0 || energy > 0 || _swapping);
    final every = moving ? _frame : (_playing ? _slowly : null);
    if (every == _every) return;
    _timer?.cancel();
    _every = every;
    _timer = every == null ? null : Timer.periodic(every, (_) => _tick(every));
  }

  void _tick(Duration passed) {
    if (!_still) {
      final dt = passed.inMicroseconds / 1e6;
      t += dt;
      _speed = _playing ? math.min(1, _speed + dt / _spinUp) : math.max(0, _speed - dt / _spinDown);
      energy = _playing ? math.min(1, energy + dt / _swayUp) : math.max(0, energy - dt / _swayDown);
      // The tape moves at one speed, so the smaller spool turns faster.
      final (l, r) = Cassette.spools(progress);
      leftTurn = (leftTurn + _speed * _tapeSpeed / l * dt) % (2 * math.pi);
      rightTurn = (rightTurn + _speed * _tapeSpeed / r * dt) % (2 * math.pi);
    }
    _moved.value++;
    _run();
  }

  Widget _text(String text, double left, double top, double width, TextStyle style, {TextAlign align = TextAlign.start}) => Positioned(
        left: left,
        top: top,
        width: width,
        child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: align, textScaler: TextScaler.noScaling, style: style),
      );

  static String _length(double seconds) {
    if (seconds <= 0) return 'C-60';
    final s = seconds.round();
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  /// One cassette's face: shell, label with the cover printed on it, the
  /// masking tape with the title, and the window onto the hubs.
  Widget _face(MediaState t, Uint8List? art, {required bool leaving}) => SizedBox.fromSize(
        size: Cassette.size,
        child: Stack(clipBehavior: Clip.none, children: [
          const Positioned.fill(child: CustomPaint(painter: _Shell())),
          Positioned.fromRect(
            rect: Cassette.label.outerRect,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: Stack(fit: StackFit.expand, children: [
                if (art == null)
                  const CustomPaint(painter: _Stripes())
                else
                  Image.memory(art, fit: BoxFit.cover, filterQuality: FilterQuality.medium, gaplessPlayback: true),
                // printed, not glowing: a little dulled, darker at the bottom for the strip
                const DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [Color(0x14000000), Color(0x00000000), Color(0x59000000)],
                      stops: [0, 0.45, 1],
                    ),
                  ),
                ),
              ]),
            ),
          ),
          // the printed strip along the bottom of the label
          const Positioned(left: 7, top: 100, width: 186, height: 19, child: CustomPaint(painter: _Strip())),
          _text(t.artist.toUpperCase(), 30, 104.5, 112, const TextStyle(fontFamily: 'Rubik', fontSize: 7.2, height: 1.2, fontWeight: FontWeight.w600, letterSpacing: 0.9, color: Color(0xFF1B1C20))),
          _text('NORMAL · TYPE I', 128, 105.5, 58, const TextStyle(fontFamily: 'Rubik', fontSize: 5.2, height: 1.2, fontWeight: FontWeight.w500, letterSpacing: 0.6, color: Color(0xFF55575D)), align: TextAlign.end),
          const Positioned(left: 15, top: 60, width: 17, height: 21, child: CustomPaint(painter: _Side())),
          _text(_length(t.duration), 160, 64.5, 30, const TextStyle(fontFamily: 'Rubik', fontSize: 9.5, height: 1.2, fontWeight: FontWeight.w700, color: Color(0xFFFFFFFF), shadows: [Shadow(color: Color(0xAA000000), blurRadius: 2)]),
              align: TextAlign.center),
          // the title, in marker on a strip of masking tape stuck across the top of the label
          Positioned(
            left: 34,
            top: 33,
            width: 132,
            height: 20,
            child: Transform.rotate(
              angle: -0.03,
              child: CustomPaint(
                painter: const _MaskingTape(),
                // written inside the torn ends, a touch below the middle
                child: Transform.translate(
                  offset: const Offset(0, 1),
                  child: Center(
                    child: SizedBox(
                      width: 114,
                      child: Text(
                        t.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.noScaling,
                        style: const TextStyle(fontFamily: 'PermanentMarker', fontSize: 11.5, height: 1.25, color: Color(0xFF17181B)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(painter: _Window(this, leaving: leaving, repaint: _moved)),
            ),
          ),
          const Positioned.fill(child: IgnorePointer(child: CustomPaint(painter: _Glare()))),
        ]),
      );

  /// A cassette placed on the card: hanging and swaying, or falling.
  Widget _placed(Widget face, {required double angle, required double dy}) => Positioned(
        left: Cassette.hang.dx - Cassette.pivot.dx,
        top: Cassette.hang.dy - Cassette.pivot.dy,
        width: Cassette.size.width,
        height: Cassette.size.height,
        child: Transform(
          transform: Matrix4.translationValues(0, dy, 0)
            ..rotateZ(angle)
            ..scaleByDouble(Cassette.scale, Cassette.scale, 1, 1),
          origin: Cassette.pivot,
          child: face,
        ),
      );

  @override
  Widget build(BuildContext context) {
    const k = Cassette.scale;
    final rest = Rect.fromLTWH(Cassette.hang.dx - Cassette.pivot.dx * k, Cassette.hang.dy, Cassette.size.width * k, Cassette.size.height * k);
    final leaving = _leaving;
    final current = RepaintBoundary(key: const ValueKey('tape'), child: _face(m, _art, leaving: false));
    final old = leaving == null ? null : RepaintBoundary(key: const ValueKey('tape-out'), child: _face(leaving, _leavingArt, leaving: true));
    final falling = old != null && _swapping && !_waiting;
    return FittedBox(
      child: SizedBox.square(
        key: const ValueKey('cassette'),
        dimension: Cassette.side,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(17), // the tape runs off the card's edges
          child: AnimatedBuilder(
            animation: Listenable.merge([_moved, _swap]),
            builder: (context, _) => Stack(children: [
              const Positioned.fill(child: CustomPaint(painter: _Card())),
              Positioned.fill(child: CustomPaint(painter: _Strands(this, front: false))),
              if (falling) _placed(old, angle: sway + tumble, dy: fallOut),
              // while the next cover is on its way, the old tape still hangs in place
              if (_waiting && old != null) _placed(old, angle: sway, dy: 0) else _placed(current, angle: sway, dy: dropIn),
              Positioned.fill(child: CustomPaint(painter: _Strands(this, front: true))),
              Positioned(
                left: 14,
                top: 12,
                width: 13,
                height: 13,
                child: m.app == 'Spotify' ? const CustomPaint(painter: _SpotifyMark()) : const Icon(LucideIcons.audioLines, size: 13, color: _ink),
              ),
              _text(m.app, 31, 11, 150, const TextStyle(fontSize: 11, height: 1.25, color: _ink, fontWeight: FontWeight.w600, shadows: [Shadow(color: Color(0xCC000000), blurRadius: 3)])),
              Positioned(left: 226, top: 12, width: 14, height: 14, child: CustomPaint(painter: _Lamp(on: _playing))),
              Positioned.fromRect(
                rect: rest,
                child: Semantics(
                  label: 'Cassette: tap to play or pause',
                  child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => widget.session.send(const Media('playpause'))),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- the strands

/// One strand of tape on the card: its centre line, and where it is in its twist.
typedef Strand = ({List<Offset> line, double phase, double twist});

/// The tape's strands at this moment, on the card: [back] ones behind the
/// cassette (dangling from above the screen, the two it hangs by, and a loose
/// loop off its corner), and [front] ones over it (caught round its corner).
class TapeStrands {
  TapeStrands(this.back, this.front);
  final List<Strand> back, front;

  /// Ribbons hanging from above the card: free ones of different lengths
  /// with curled ends, and the two the cassette hangs by, pulled taut.
  static TapeStrands of(CassetteState deck) {
    final t = deck.t, e = deck.energy, on = deck.onCard;
    final spin = t * 0.8 * e; // the twist rolling down the strands while it plays

    // A free strand: hangs from (x, above the card) down to [length], swinging
    // more the further down, its end curled.
    Strand free(double x, double length, double phase, {double lean = 0, double curl = 1}) {
      final line = <Offset>[];
      for (var i = 0; i <= 24; i++) {
        final f = i / 24;
        final swing = (0.8 + 5.5 * e) * math.pow(f, 1.3) * math.sin(2 * math.pi * t / 3.1 + phase - 2.2 * f);
        final rest = 2.2 * math.sin(phase * 3 + f * 5.5); // never quite straight
        line.add(Offset(x + lean * f + swing + rest, -14 + (length + 14) * f));
      }
      final end = line.last, side = curl;
      line.addAll([end + Offset(1.5 * side, 6), end + Offset(6 * side, 9), end + Offset(10 * side, 6), end + Offset(9 * side, 1)]);
      return (line: _spline(line, per: 3), phase: phase * 2 + spin, twist: 0.022 + 0.004 * phase);
    }

    // A taut strand from above the card to a point on the cassette's head edge.
    Strand taut(double x, Offset at, double phase) {
      final end = on(at), top = Offset(x, -14);
      final d = end - top;
      final n = Offset(-d.dy, d.dx) / d.distance;
      return (
        line: [for (var i = 0; i <= 20; i++) top + d * (i / 20) + n * (math.sin(math.pi * i / 20) * (1.2 + 1.5 * e * math.sin(2 * math.pi * t / 2.3 + phase)))],
        phase: phase + spin,
        twist: 0.03,
      );
    }

    // Below the cassette, a strand hangs under its own weight, swinging a little behind it.
    List<Offset> tail(Offset from, double phase, {double lean = 0}) => [
          for (var k = 1; k <= 6; k++) from + Offset(lean * k + math.sin(2 * math.pi * t / 2.7 + k * 0.6 + phase) * (0.5 + 2.2 * e) * k * 0.6, 20.0 * k),
        ];

    // Off the head edge's right end, out and round the corner in a loose loop, and away down.
    final loop = [
      for (final p in const [
        Offset(158, 0.5), Offset(176, -10), Offset(200, -6), Offset(214, 16), Offset(212, 52), Offset(203, 86), //
        Offset(208, 112), Offset(226, 118), Offset(234, 100), Offset(221, 90), Offset(208, 104), Offset(206, 132),
      ])
        on(p),
    ];
    // Off the head edge's left end, round the left side and over the bottom corner: the cassette's caught in it.
    final caught = [
      for (final p in const [Offset(40, 0.5), Offset(24, -9), Offset(2, -6), Offset(-10, 20), Offset(-9, 62), Offset(-4, 98), Offset(10, 120), Offset(28, 131)]) on(p),
    ];

    return TapeStrands(
      [
        free(20, 214, 0.3, lean: 3),
        free(118, 34, 2.4, curl: -1),
        free(224, 50, 1.1, lean: -3),
        free(243, 300, 4.2, lean: -5, curl: -1),
        taut(86, const Offset(64, 0.5), 0.6),
        taut(170, const Offset(136, 0.5), 2.0),
        (line: _spline([...loop, ...tail(loop.last, 0.5, lean: 0.5)]), phase: 0.7 - spin, twist: 0.035),
      ],
      [(line: _spline([...caught, ...tail(caught.last, 2.1, lean: 0.9)]), phase: 2.4 + spin, twist: 0.03)],
    );
  }
}

/// A smooth line through [p] (Catmull–Rom), [per] steps between points.
List<Offset> _spline(List<Offset> p, {int per = 6}) {
  final out = <Offset>[p.first];
  for (var i = 0; i < p.length - 1; i++) {
    final p0 = p[math.max(0, i - 1)], p1 = p[i], p2 = p[i + 1], p3 = p[math.min(p.length - 1, i + 2)];
    for (var j = 1; j <= per; j++) {
      final s = j / per, s2 = s * s, s3 = s2 * s;
      out.add((p1 * 2 + (p2 - p0) * s + (p0 * 2 - p1 * 5 + p2 * 4 - p3) * s2 + (p1 * 3 - p0 - p2 * 3 + p3) * s3) * 0.5);
    }
  }
  return out;
}

/// Draws a ribbon of tape along [line], [width] wide (real tape is 3.81 mm),
/// twisting as it goes: the glossy oxide face catching the light, the dull
/// back, and a dark hairline where it's edge-on.
void _tape(Canvas canvas, List<Offset> line, {required double phase, required double twist, double width = 6.2}) {
  if (line.length < 2) return;
  final left = <Offset>[], right = <Offset>[], faces = <double>[];
  var along = 0.0;
  for (var i = 0; i < line.length; i++) {
    if (i > 0) along += (line[i] - line[i - 1]).distance;
    final tangent = line[math.min(line.length - 1, i + 1)] - line[math.max(0, i - 1)];
    final len = tangent.distance;
    final n = len == 0 ? const Offset(0, 1) : Offset(-tangent.dy, tangent.dx) / len;
    final face = math.cos(phase + twist * along);
    final half = math.max(0.35, width / 2 * face.abs());
    left.add(line[i] + n * half);
    right.add(line[i] - n * half);
    faces.add(face);
  }
  final paint = Paint()..isAntiAlias = true;
  for (var i = 0; i < line.length - 1; i++) {
    final face = (faces[i] + faces[i + 1]) / 2;
    final Color colour;
    if (face.abs() < 0.12) {
      colour = const Color(0xFF1E0D06); // edge-on
    } else if (face > 0) {
      // the oxide side: deep brown, warm as it turns to the light, a bright sheen near square-on
      final lit = math.pow(face, 2.4).toDouble();
      final sheen = math.pow(math.max(0.0, 1 - (face - 0.97).abs() * 14), 2).toDouble();
      colour = Color.lerp(Color.lerp(const Color(0xFF3A170A), const Color(0xFF8A4526), lit)!, const Color(0xFFE9B48A), sheen * 0.6)!;
    } else {
      colour = Color.lerp(const Color(0xFF2A1209), const Color(0xFF5E3520), math.pow(-face, 1.5).toDouble())!; // the dull back
    }
    final quad = Path()
      ..moveTo(left[i].dx, left[i].dy)
      ..lineTo(left[i + 1].dx, left[i + 1].dy)
      ..lineTo(right[i + 1].dx, right[i + 1].dy)
      ..lineTo(right[i].dx, right[i].dy)
      ..close();
    paint
      ..color = colour
      ..style = PaintingStyle.fill;
    canvas.drawPath(quad, paint);
    paint
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.4; // no seams between the pieces
    canvas.drawPath(quad, paint);
  }
}

/// The strands behind the cassette, or the ones over it, each with a soft shadow.
class _Strands extends CustomPainter {
  _Strands(this.deck, {required this.front});
  final CassetteState deck;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    final strands = TapeStrands.of(deck);
    final shadow = Paint()
      ..color = const Color(0x66000000)
      ..strokeWidth = 4.5
      ..style = PaintingStyle.stroke
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3);
    for (final s in front ? strands.front : strands.back) {
      canvas.drawPoints(PointMode.polygon, [for (final p in s.line) p + const Offset(3, 5)], shadow);
      _tape(canvas, s.line, phase: s.phase, twist: s.twist);
    }
  }

  @override
  bool shouldRepaint(_Strands old) => true;
}

// ---------------------------------------------------------------- the cassette

Paint _fill(Color c) => Paint()
  ..color = c
  ..isAntiAlias = true;

Paint _line(Color c, double width) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round
  ..isAntiAlias = true;

/// The black glass card, as the turntable's, with a soft light from above
/// where the tape hangs.
class _Card extends CustomPainter {
  const _Card();

  @override
  void paint(Canvas canvas, Size size) {
    final card = RRect.fromLTRBR(0.6, 0.6, size.width - 0.6, size.height - 0.6, const Radius.circular(17));
    canvas.drawRRect(card, _fill(const Color(0xD0000000)));
    canvas.drawRRect(
      card,
      Paint()
        ..shader = const RadialGradient(
          center: Alignment(0, -0.35),
          radius: 0.8,
          colors: [Color(0x1CFFE8D0), Color(0x00000000)],
        ).createShader(Offset.zero & size),
    );
    canvas.drawRRect(card, _line(const Color(0xFF46484E), 1.2));
  }

  @override
  bool shouldRepaint(_Card old) => false;
}

/// The play lamp: glowing red while the tape runs, like a deck's.
class _Lamp extends CustomPainter {
  const _Lamp({required this.on});
  final bool on;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    canvas.drawCircle(c, 5.2, _fill(const Color(0xFF0B0C0E)));
    if (on) {
      for (final (radius, alpha, blur) in const [(8.0, 0.35, 6.0), (4.2, 0.85, 2.5)]) {
        canvas.drawCircle(
            c,
            radius,
            Paint()
              ..color = const Color(0xFFFF4A3D).withValues(alpha: alpha)
              ..maskFilter = MaskFilter.blur(BlurStyle.normal, blur));
      }
    }
    canvas.drawCircle(c, 2.6, _fill(on ? const Color(0xFFFFE3DF) : const Color(0xFF6B3A36)));
  }

  @override
  bool shouldRepaint(_Lamp old) => old.on != on;
}

/// What never moves on a cassette: the smoked shell with its shadow and
/// screws, and the head edge along the top, with its capstan and guide holes
/// and the tape running across it.
class _Shell extends CustomPainter {
  const _Shell();

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromLTRBR(0, 0, size.width, size.height, const Radius.circular(6.5));
    canvas.drawRRect(body.shift(const Offset(5, 9)), Paint()..color = const Color(0xA0000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8));
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF34363C), Color(0xFF1C1D21), Color(0xFF26272C)],
          stops: [0, 0.55, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.drawRRect(body.deflate(0.5), _line(const Color(0xFF5A5C63), 1));
    canvas.drawRRect(body.deflate(2.2), _line(const Color(0x33000000), 1.4)); // the moulded rim

    // the head edge: a raised panel with the holes the deck's capstans and guides go through
    final head = Path()
      ..moveTo(27, 0)
      ..lineTo(173, 0)
      ..lineTo(166, 21)
      ..lineTo(34, 21)
      ..close();
    canvas.drawPath(head, _fill(const Color(0xFF2E3035)));
    canvas.drawPath(head, _line(const Color(0xFF4C4E55), 0.8));
    canvas.drawLine(const Offset(34, 21), const Offset(166, 21), _line(const Color(0x66000000), 1.2));
    for (final x in const [49.0, 151.0]) {
      canvas.drawCircle(Offset(x, 10), 3.6, _fill(const Color(0xFF07080A)));
      canvas.drawCircle(Offset(x, 10), 3.6, _line(const Color(0xFF55575E), 0.7));
    }
    for (final x in const [70.0, 126.0]) {
      canvas.drawRRect(RRect.fromLTRBR(x, 6.5, x + 4, 12.5, const Radius.circular(0.8)), _fill(const Color(0xFF07080A)));
    }
    canvas.drawRRect(RRect.fromLTRBR(91, 5, 109, 13, const Radius.circular(1)), _fill(const Color(0xFF07080A)));
    canvas.drawRect(const Rect.fromLTRB(93, 7.5, 107, 10.5), _fill(const Color(0xFF8C6B45))); // the felt pressure pad
    canvas.drawRect(const Rect.fromLTRB(29, 0.2, 171, 1.6), _fill(const Color(0xFF5A2A14))); // the tape across the opening

    // five screws: the corners, and one under the head edge
    for (final c in const [Offset(6.5, 6.5), Offset(193.5, 6.5), Offset(6.5, 121.5), Offset(193.5, 121.5), Offset(100, 25.5)]) {
      canvas.drawCircle(c, 2.6, Paint()..shader = const RadialGradient(center: Alignment(-0.4, -0.4), colors: [Color(0xFFB8BAC0), Color(0xFF4A4C52)]).createShader(Rect.fromCircle(center: c, radius: 2.6)));
      canvas.drawLine(c + const Offset(-1.5, -0.6), c + const Offset(1.5, 0.6), _line(const Color(0xFF1B1C1F), 0.7));
    }

    // grip ridges either side of the label
    for (var i = 0; i < 6; i++) {
      final y = 46.0 + i * 6.5;
      canvas.drawLine(Offset(1.6, y), Offset(5, y), _line(const Color(0xFF3E4046), 0.9));
      canvas.drawLine(Offset(195, y), Offset(198.4, y), _line(const Color(0xFF3E4046), 0.9));
    }
  }

  @override
  bool shouldRepaint(_Shell old) => false;
}

/// The label's colour when there's no cover: cream, with the classic stripes.
class _Stripes extends CustomPainter {
  const _Stripes();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, _fill(const Color(0xFFEDE4CF)));
    const colours = [Color(0xFFD9481F), Color(0xFFEE8A24), Color(0xFFF4C542)];
    for (final (i, c) in colours.indexed) {
      canvas.drawRect(Rect.fromLTWH(0, 26 + i * 5.0, size.width, 5), _fill(c));
    }
  }

  @override
  bool shouldRepaint(_Stripes old) => false;
}

/// The printed white strip along the bottom of the label.
class _Strip extends CustomPainter {
  const _Strip();

  @override
  void paint(Canvas canvas, Size size) {
    final strip = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0)
      ..lineTo(size.width, size.height - 3)
      ..arcToPoint(Offset(size.width - 3, size.height), radius: const Radius.circular(3))
      ..lineTo(3, size.height)
      ..arcToPoint(Offset(0, size.height - 3), radius: const Radius.circular(3))
      ..close();
    canvas.drawPath(strip, _fill(const Color(0xFFF1ECE0)));
    canvas.drawLine(const Offset(0, 0.4), Offset(size.width, 0.4), _line(const Color(0xFF1B1C20), 0.8));
  }

  @override
  bool shouldRepaint(_Strip old) => false;
}

/// The side, printed in a box: "SIDE" over a big A.
class _Side extends CustomPainter {
  const _Side();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(1.5)), _fill(const Color(0xFFF1ECE0)));
    void text(String s, double fontSize, double y, FontWeight weight) {
      final p = TextPainter(
        text: TextSpan(text: s, style: TextStyle(fontFamily: 'Rubik', fontSize: fontSize, fontWeight: weight, color: const Color(0xFF17181B), height: 1)),
        textDirection: TextDirection.ltr,
      )..layout();
      p.paint(canvas, Offset((size.width - p.width) / 2, y));
    }

    text('A', 12, 2, FontWeight.w700);
    text('SIDE', 4.4, 15, FontWeight.w600);
  }

  @override
  bool shouldRepaint(_Side old) => false;
}

/// A strip of masking tape: off-white crêpe paper, a little see-through,
/// with torn ends.
class _MaskingTape extends CustomPainter {
  const _MaskingTape();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final strip = Path()..moveTo(2, 0);
    for (var y = 0.0; y <= h; y += h / 6) {
      strip.lineTo(y.round().isEven ? 0 : 2.4, y); // the torn left end
    }
    strip.lineTo(w - 2, h);
    for (var y = h; y >= 0; y -= h / 6) {
      strip.lineTo(y.round().isEven ? w : w - 2.4, y); // the torn right end
    }
    strip.close();
    canvas.drawPath(strip.shift(const Offset(0.6, 1)), Paint()..color = const Color(0x40000000)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.2));
    canvas.drawPath(strip, _fill(const Color(0xF2E9DFC4)));
    for (var x = 4.0; x < w - 4; x += 3.2) {
      canvas.drawLine(Offset(x, 1), Offset(x + 0.6, h - 1), _line(const Color(0x0F5A4A2A), 0.6)); // the crêpe
    }
  }

  @override
  bool shouldRepaint(_MaskingTape old) => false;
}

/// The window onto the works: smoked glass, the two spools of brown tape
/// sized by the progress, the white hubs turning, and the clear strip with
/// its scale between them.
class _Window extends CustomPainter {
  const _Window(this.deck, {required this.leaving, required super.repaint});
  final CassetteState deck;
  final bool leaving;

  @override
  void paint(Canvas canvas, Size size) {
    final window = Cassette.window;
    canvas.drawRRect(window.inflate(1.6), _fill(const Color(0xFF0B0C0E))); // the label's cut edge
    canvas.save();
    canvas.clipRRect(window);
    canvas.drawRRect(window, _fill(const Color(0xFF15161A)));
    final (l, r) = Cassette.spools(leaving ? deck.leavingProgress : deck.progress);
    for (final (c, radius, turn) in [(Cassette.hubs[0], l, deck.leftTurn), (Cassette.hubs[1], r, deck.rightTurn)]) {
      _spool(canvas, c, radius, leaving ? 0 : turn);
    }
    // the clear strip, its frame and the 0–50–100 scale
    canvas.drawRect(Cassette.clear, _fill(const Color(0x30B9C2CC)));
    canvas.drawRect(Cassette.clear, _line(const Color(0x66D9DEE4), 0.6));
    for (var i = 0; i <= 10; i++) {
      final x = Cassette.clear.left + 3 + i * (Cassette.clear.width - 6) / 10;
      canvas.drawLine(Offset(x, Cassette.clear.top + 1.5), Offset(x, Cassette.clear.top + (i % 5 == 0 ? 5 : 3)), _line(const Color(0xAAE6E9ED), 0.45));
    }
    // smoked glass over it all, with a glint
    canvas.drawRRect(
      window,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x26FFFFFF), Color(0x00FFFFFF), Color(0x10FFFFFF), Color(0x00FFFFFF)],
          stops: [0, 0.3, 0.55, 1],
        ).createShader(window.outerRect),
    );
    canvas.restore();
  }

  void _spool(Canvas canvas, Offset c, double radius, double turn) {
    if (radius > Cassette.core + 0.5) {
      canvas.drawCircle(
        c,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: const [Color(0xFF2E1408), Color(0xFF5B2C15), Color(0xFF7A4022)],
            stops: [Cassette.core / radius, 0.86, 1],
          ).createShader(Rect.fromCircle(center: c, radius: radius)),
      );
      for (var w = Cassette.core + 2.5; w < radius - 1; w += 2.6) {
        canvas.drawCircle(c, w, _line(const Color(0x16000000), 0.45)); // the windings
      }
      canvas.drawCircle(c, radius - 0.4, _line(const Color(0x33E7B48A), 0.7)); // the pack's shiny edge
      for (final a in [turn, turn + math.pi]) {
        final dir = Offset(math.cos(a), math.sin(a));
        canvas.drawLine(c + dir * (Cassette.core + 1.5), c + dir * (radius - 2), _line(const Color(0x1AFFFFFF), 0.9));
      }
    }
    // the hub: a white ring with six teeth inside, turning
    canvas.drawCircle(c, Cassette.core, _fill(const Color(0xFFE6E2D8)));
    canvas.drawCircle(c, Cassette.core, _line(const Color(0x66000000), 0.6));
    canvas.drawCircle(c, 7.2, _fill(const Color(0xFF0E0F12)));
    for (var i = 0; i < 6; i++) {
      final a = turn + i * math.pi / 3;
      final dir = Offset(math.cos(a), math.sin(a));
      final side = Offset(-dir.dy, dir.dx);
      canvas.drawPath(
        Path()
          ..moveTo((c + dir * 7.4 + side * 1.3).dx, (c + dir * 7.4 + side * 1.3).dy)
          ..lineTo((c + dir * 4.6 + side * 0.9).dx, (c + dir * 4.6 + side * 0.9).dy)
          ..lineTo((c + dir * 4.6 - side * 0.9).dx, (c + dir * 4.6 - side * 0.9).dy)
          ..lineTo((c + dir * 7.4 - side * 1.3).dx, (c + dir * 7.4 - side * 1.3).dy)
          ..close(),
        _fill(const Color(0xFFE6E2D8)),
      );
    }
  }

  @override
  bool shouldRepaint(_Window old) => true;
}

/// The light on the smoked plastic: a broad sheen down from the top left.
class _Glare extends CustomPainter {
  const _Glare();

  @override
  void paint(Canvas canvas, Size size) {
    final body = RRect.fromLTRBR(0, 0, size.width, size.height, const Radius.circular(6.5));
    canvas.drawRRect(
      body,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment(-1, -1),
          end: Alignment(0.6, 1),
          colors: [Color(0x1EFFFFFF), Color(0x00FFFFFF), Color(0x00FFFFFF), Color(0x0AFFFFFF)],
          stops: [0, 0.32, 0.8, 1],
        ).createShader(Offset.zero & size),
    );
  }

  @override
  bool shouldRepaint(_Glare old) => false;
}

/// Spotify's mark, as on the turntable: three arcs in a disc.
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
