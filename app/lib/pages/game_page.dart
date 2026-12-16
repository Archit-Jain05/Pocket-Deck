import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import 'leaderboard.dart';
import '../session.dart';

enum ThingKind { mug, mouse, books, lamp }

/// Something in the runner's way. Sizes are in the game's own units: the world is
/// 100 high on every screen, and as wide as the screen's shape makes it.
class Thing {
  Thing(this.kind, this.x);
  final ThingKind kind;
  double x;
  double get width => switch (kind) { ThingKind.mug => 7, ThingKind.mouse => 12, ThingKind.books => 10, ThingKind.lamp => 11 };
  double get height => switch (kind) { ThingKind.mug => 10, ThingKind.mouse => 7, ThingKind.books => 9, ThingKind.lamp => 92 };

  /// Off the ground: a lamp hangs to head height from the ceiling, so the only
  /// way past is under it.
  double get bottom => kind == ThingKind.lamp ? 10.5 : 0;
}

/// Cat Hop's rules, apart from the drawing.
class CatHop {
  CatHop([Random? random]) : _random = random ?? Random();
  final Random _random;

  // size and duckSize include the skateboard
  static const runnerX = 20.0, size = 13.0, duckSize = 9.0, topSpeed = 180.0, _jump = 165.0, _gravity = 520.0, _slack = 1.5;

  var y = 0.0;
  var _rise = 0.0;
  var speed = 70.0;
  var duck = false;
  var distance = 0.0;
  var over = false;
  final things = <Thing>[];
  var _next = 0.0; // how far to run before the next thing comes in

  int get score => distance ~/ 10;

  /// The day turns light at [lightAt] and dark again at [nightAt]; from [closerAt] things come
  /// closer together; from [swapAt] to [steadyAt] light and dark swap every second. Levels 1 and 2 also raise the top speed.
  static const lightAt = 1500, nightAt = 2000, closerAt = 2500, swapAt = 3000, steadyAt = 4000;
  bool get swapping => score >= swapAt && score < steadyAt;
  bool get light => swapping ? _past.floor().isEven : score >= lightAt && score < nightAt;

  var _time = 0.0;

  /// Every couple of seconds on the ground the cat kicks off: 0 to 1 through the kick, else null.
  double? get push {
    final t = _time % 1.8 - 1.0; // rides first, then kicks
    return y == 0 && !duck && t >= 0 && t < 0.6 ? t / 0.6 : null;
  }

  var _past = 0.0; // seconds since [swapAt]

  int get level => score >= closerAt ? 2 : (score >= lightAt ? 1 : 0);

  /// Seconds since leaving the ground, for the board flip.
  var air = 0.0;

  /// How far round the board's flip is, 0 to 1 over a whole jump; 0 on the ground.
  double get flip => y == 0 ? 0 : min(1.0, air / (2 * _jump / _gravity));

  /// 0 in the dark, 1 in the light: eases over a second or so when the level changes.
  var tone = 0.0;

  // seconds between things: a jump takes 0.63 s, so never under ~0.78 (always a way through)
  static const _gapLow = [0.9, 0.9, 0.78], _gapSpan = [0.9, 0.9, 0.4];

  /// How tall the cat is now.
  double get height => duck && y == 0 ? duckSize : size;

  void jump() {
    if (!over && y == 0) _rise = _jump;
  }

  /// Moves on [dt] seconds; things come in at [width], the right edge.
  void step(double dt, double width) {
    if (over) return;
    speed = min(topSpeed + 20.0 * level, speed + dt * 2.5); // faster and faster
    // past [swapAt] the change is quick, so each second really is one or the other
    tone += ((light ? 1.0 : 0.0) - tone) * min(1.0, dt * (swapping ? 12 : 3));
    if (swapping) _past += dt;
    _time += dt;
    distance += speed * dt;
    y += _rise * dt;
    _rise -= _gravity * (duck ? 2.5 : 1) * dt; // ducking in the air drops the cat
    if (y <= 0) y = _rise = 0;
    air = y > 0 ? air + dt : 0;

    for (final t in things) {
      t.x -= speed * dt;
    }
    things.removeWhere((t) => t.x + t.width < 0);
    _next -= speed * dt;
    if (_next <= 0) {
      things.add(Thing(ThingKind.values[_random.nextInt(distance < 400 ? 3 : 4)], width));
      // At least a whole jump's time apart, so there's always a way through.
      _next = speed * (_gapLow[level] + _random.nextDouble() * _gapSpan[level]);
    }

    over = things.any((t) =>
        t.x + _slack < runnerX + size &&
        t.x + t.width - _slack > runnerX &&
        y + _slack < t.bottom + t.height &&
        y + height - _slack > t.bottom);
  }
}

/// A little runner for the wait: tap to jump.
class GamePage extends StatefulWidget {
  const GamePage({super.key, required this.session});
  final Session session;

  @override
  State<GamePage> createState() => _GamePageState();
}

class _GamePageState extends State<GamePage> with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late final _cheer = AnimationController(vsync: this, duration: const Duration(seconds: 3));
  late var _toBeat = widget.session.store.gameBest;
  var _cheered = false;
  final _frame = ValueNotifier(0);
  var _game = CatHop();
  var _width = 200.0;
  var _last = Duration.zero;

  /// The cat's picture; until it has loaded (and in tests) the cat is drawn with shapes.
  ui.Image? _sprite;

  @override
  void initState() {
    super.initState();
    _loadSprite();
  }

  Future<void> _loadSprite() async {
    final data = await rootBundle.load('assets/game/cat.png');
    final frame = await (await ui.instantiateImageCodec(data.buffer.asUint8List())).getNextFrame();
    if (!mounted) return frame.image.dispose();
    setState(() => _sprite = frame.image);
  }

  void _tick(Duration now) {
    // a long gap (the app was away) mustn't throw the runner through a wall
    final dt = min(0.05, (now - _last).inMicroseconds / 1e6);
    _last = now;
    _game.step(dt, _width);
    _frame.value++;
    // the first run ever has no record to break
    if (!_cheered && _toBeat > 0 && _game.score > _toBeat) {
      _cheered = true;
      buzz();
      _cheer.forward(from: 0);
    }
    if (_game.over) {
      _ticker.stop();
      _keep();
      setState(() {});
    }
  }

  void _keep() {
    final store = widget.session.store;
    if (_game.score > store.gameBest) {
      store.gameBest = _game.score;
      store.save();
      widget.session.sync.submitScore(_game.score); // a new best reaches the leaderboard now; nothing if signed out
    }
  }

  void _start() => setState(() {
        if (_game.over) _game = CatHop();
        _toBeat = widget.session.store.gameBest;
        _cheered = false;
        _cheer.reset();
        _last = Duration.zero;
        _ticker.start();
      });

  /// A touch anywhere but the Duck button. After a crash only Restart starts again.
  void _tap() {
    if (_ticker.isActive) return _game.jump();
    if (!_game.over) _start();
  }

  @override
  void dispose() {
    _keep(); // swiped away mid-run
    _sprite?.dispose();
    _cheer.dispose();
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    // text turns dark with the day
    Color ink() => Color.lerp(C.text, const Color(0xFF1B1D21), _game.tone)!;
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Glass(
        child: LayoutBuilder(builder: (context, box) {
          _width = 100 * box.maxWidth / max(1, box.maxHeight);
          return Stack(children: [
            Positioned.fill(
              child: Listener(
                behavior: HitTestBehavior.opaque,
                onPointerDown: (_) => _tap(),
                child: CustomPaint(painter: _Scene(_game, _frame, _sprite)),
              ),
            ),
            Positioned(
              top: 16,
              right: 16,
              child: ValueListenableBuilder(
                valueListenable: _frame,
                builder: (context, _, _) => Text('${_game.score}   Lv ${_game.level + 1}   best ${max(widget.session.store.gameBest, _game.score)}', style: mono(t.titleMedium!).copyWith(color: ink())),
              ),
            ),
            if (!_ticker.isActive)
              Positioned(
                top: 4,
                left: 4,
                child: IconButton(tooltip: 'Leaderboard', onPressed: () => showLeaderboard(context, widget.session), icon: Icon(LucideIcons.trophy, color: ink())),
              ),
            Positioned(
              left: 16,
              bottom: 8,
              child: Listener(
                onPointerDown: (_) => _game.duck = true,
                onPointerUp: (_) => _game.duck = false,
                onPointerCancel: (_) => _game.duck = false,
                child: Container(
                  width: 96,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(8)),
                  child: Text('Duck', style: t.titleMedium!.copyWith(color: C.text)),
                ),
              ),
            ),
            if (!_ticker.isActive)
              Align(
                alignment: const Alignment(0, -0.3),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(mainAxisSize: MainAxisSize.min, spacing: 16, children: [
                    // the words let a tap through to the game
                    IgnorePointer(child: Text(_game.over ? 'Bonk! You scored ${_game.score}' : 'Cat Hop: tap to jump', style: t.titleLarge!.copyWith(color: ink()))),
                    if (_game.over) FilledButton.icon(onPressed: _start, icon: const Icon(LucideIcons.rotateCcw), label: const Text('Restart')),
                  ]),
                ),
              ),
            Positioned(top: 48, left: 0, right: 0, child: _Achievement(_cheer)),
          ]);
        }),
      ),
    );
  }
}

/// "New high score": drops in with a bounce, stays, and lifts away.
class _Achievement extends StatelessWidget {
  const _Achievement(this.run);
  final Animation<double> run;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        child: AnimatedBuilder(
          animation: run,
          builder: (context, _) {
            if (run.value == 0 || run.isCompleted) return const SizedBox.shrink();
            final in_ = Curves.elasticOut.transform((run.value / 0.3).clamp(0, 1));
            final out = Curves.easeIn.transform(((run.value - 0.85) / 0.15).clamp(0, 1));
            return Opacity(
              opacity: 1 - out,
              child: Transform.translate(
                offset: Offset(0, -24 * out),
                child: Transform.scale(
                  scale: in_,
                  child: Center(
                    child: DecoratedBox(
                      decoration: BoxDecoration(color: C.surface, borderRadius: BorderRadius.circular(32), border: Border.all(color: C.watch, width: 2)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                        child: Row(mainAxisSize: MainAxisSize.min, spacing: 16, children: [
                          // the trophy spins once as it lands
                          Transform.rotate(angle: (1 - (run.value / 0.3).clamp(0, 1)) * 2 * pi, child: const Icon(LucideIcons.trophy, size: 32, color: C.watch)),
                          Text('New high score!', style: Theme.of(context).textTheme.titleLarge),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      );
}

class _Scene extends CustomPainter {
  _Scene(this.game, Listenable frame, this.sprite) : super(repaint: frame);
  final CatHop game;
  final ui.Image? sprite;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    final tone = game.tone;
    Color pick(Color dark, Color light) => Color.lerp(dark, light, tone)!;
    // the light day covers the dark glass
    if (tone > 0) canvas.drawRect(Offset.zero & size, Paint()..color = Color.fromRGBO(0xF3, 0xF1, 0xEA, tone));
    final unit = size.height / 100;
    final ground = size.height * 0.82;
    canvas.translate(0, ground);
    canvas.scale(unit, -unit); // game units, up is up
    final line = Paint()
      ..color = pick(C.muted, const Color(0xFF6B6F76))
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    final width = size.width / unit;
    canvas.drawLine(Offset.zero, Offset(width, 0), line);
    for (var x = -game.distance % 24; x < width; x += 24) {
      canvas.drawLine(Offset(x, -4), Offset(x + 6, -4), line);
    }

    _board(canvas, CatHop.runnerX, game.y, game.flip);
    // the cat rides on the deck, and lifts clear of it while it flips
    _cat(canvas, CatHop.runnerX, game.y + 2.4 + 2 * sin(pi * game.flip));

    final fill = Paint()..color = pick(C.text, const Color(0xFF2A2D33));
    final ink = pick(C.text, const Color(0xFF2A2D33)), soft = pick(C.muted, const Color(0xFF6B6F76));
    for (final t in game.things) {
      switch (t.kind) {
        case ThingKind.mug:
          canvas.drawRRect(RRect.fromLTRBR(t.x, 0, t.x + 5.5, t.height, const Radius.circular(1.2)), fill);
          canvas.drawArc(Rect.fromLTWH(t.x + 3.5, 2.5, 3.5, 5), -pi / 2, pi, false, line..color = ink..strokeWidth = 1.2);
        case ThingKind.mouse:
          // nose towards the cat, tail trailing
          canvas.drawPath(
            Path()
              ..moveTo(t.x, 1.2)
              ..quadraticBezierTo(t.x + 2.5, 6, t.x + 6.5, 5.5)
              ..quadraticBezierTo(t.x + 10, 5, t.x + 9.5, 0.6)
              ..lineTo(t.x + 1, 0.6)
              ..close(),
            Paint()..color = soft,
          );
          canvas.drawCircle(Offset(t.x + 4.8, 5.8), 1.8, Paint()..color = soft);
          canvas.drawCircle(Offset(t.x + 4.8, 5.8), 0.9, Paint()..color = const Color(0xFFE8A0AA));
          canvas.drawCircle(Offset(t.x + 2.4, 2.8), 0.5, Paint()..color = const Color(0xFF1B1D21));
          canvas.drawPath(
            Path()
              ..moveTo(t.x + 9.2, 1.5)
              ..quadraticBezierTo(t.x + 12, 0.5, t.x + 12, 4),
            line..color = soft..strokeWidth = 0.6,
          );
        case ThingKind.books:
          for (final (i, color) in const [C.accent, C.watch, Color(0xFFE5533D)].indexed) {
            final inset = i.isOdd ? 1.2 : 0.0;
            canvas.drawRRect(RRect.fromLTRBR(t.x + inset, i * 3.0, t.x + 10 - (i == 2 ? 1 : 0), i * 3.0 + 2.6, const Radius.circular(0.6)), Paint()..color = color);
          }
        case ThingKind.lamp:
          final b = t.bottom, mid = t.x + t.width / 2;
          canvas.drawLine(Offset(mid, b + 8), Offset(mid, 100), line..color = soft..strokeWidth = 0.8);
          canvas.drawPath(
            Path()
              ..moveTo(t.x, b + 1.5)
              ..lineTo(mid - 2.5, b + 9)
              ..lineTo(mid + 2.5, b + 9)
              ..lineTo(t.x + t.width, b + 1.5)
              ..close(),
            fill,
          );
          canvas.drawCircle(Offset(mid, b + 1.2), 1.4, Paint()..color = C.watch);
      }
    }
  }

  /// The board under the cat: its wheels turn with the distance run, and in a jump it flips
  /// once along its length (seen side on: it narrows to an edge, shows its underside, comes back).
  void _board(Canvas canvas, double x, double y, double flip) {
    canvas.save();
    canvas.translate(x + CatHop.size / 2, y + 1.8 - 1.5 * sin(pi * flip)); // drops away from the paws mid flip
    final turn = cos(2 * pi * flip);
    canvas.scale(1, turn.abs() < 0.12 ? (turn < 0 ? -0.12 : 0.12) : turn);
    final deck = Paint()..color = turn >= 0 ? const Color(0xFFE5533D) : C.watch;
    // a flat deck with both ends kicked up
    canvas.drawPath(
      Path()
        ..moveTo(-8, 1.6)
        ..quadraticBezierTo(-7, 0.2, -5, 0.1)
        ..lineTo(5, 0.1)
        ..quadraticBezierTo(7, 0.2, 8, 1.6),
      Paint()
        ..color = deck.color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeCap = StrokeCap.round,
    );
    for (final at in const [-4.5, 4.5]) {
      final hub = Offset(at, -0.9);
      canvas.drawCircle(hub, 1.2, Paint()..color = Color.lerp(C.text, const Color(0xFF2A2D33), game.tone)!);
      final spoke = Offset.fromDirection(-game.distance * 0.15, 0.95);
      canvas.drawLine(
        hub - spoke,
        hub + spoke,
        Paint()
          ..color = C.muted
          ..strokeWidth = 0.45,
      );
    }
    canvas.restore();
  }

  /// The kicking leg: down off the back of the board, swept along the ground, and up again.
  /// [y] is the cat's paws on the deck, [t] how far through the kick.
  void _leg(Canvas canvas, double x, double y, double t) {
    final hip = Offset(x + 1.4, y + 3.4);
    final onBoard = Offset(x + 0.6, y + 0.6), down = Offset(x - 0.5, y - 2.1), back = Offset(x - 5.5, y - 2.1);
    final paw = t < 0.25
        ? Offset.lerp(onBoard, down, t / 0.25)!
        : t < 0.7
            ? Offset.lerp(down, back, (t - 0.25) / 0.45)!
            : Offset.lerp(back, onBoard, (t - 0.7) / 0.3)!;
    // in the picture's own blocky style: squares on its pixel grid, outline under fur
    const px = 0.55;
    final knee = Offset.lerp(hip, paw, 0.5)! + const Offset(-0.7, 0.2);
    final cells = <Offset>[
      for (final (from, to) in [(hip, knee), (knee, paw)])
        for (var i = 0; i <= 8; i++) Offset.lerp(from, to, i / 8)!,
    ];
    void stamp(Offset at, double side, Color color) => canvas.drawRect(
          Rect.fromCenter(center: Offset((at.dx / px).round() * px, (at.dy / px).round() * px), width: side, height: side),
          Paint()
            ..color = color
            ..isAntiAlias = false,
        );
    for (final c in cells) {
      stamp(c, 3 * px, const Color(0xFFC46F1D));
    }
    for (final c in cells) {
      stamp(c, px * 1.5, const Color(0xFFEE9638));
    }
    stamp(paw, 2 * px, const Color(0xFFFFFFFF));
  }

  /// A cat side on, facing the way it runs: [y] is how high its paws are.
  void _cat(Canvas canvas, double x, double y) {
    canvas.save();
    // ducking: the cat flattens and stretches on its board
    if (game.duck && game.y == 0) {
      canvas.translate(x, y);
      canvas.scale(1.15, 0.6);
      canvas.translate(-x, -y);
    }
    final running = game.y == 0 && (game.distance ~/ 8).isEven;
    if (sprite case final img?) {
      // the picture, hopping a little as it runs; the world is drawn upside down, so flip it back
      canvas.translate(x - 1.5, y + 11 + (running ? 0.3 : 0));
      canvas.scale(1, -1);
      final kick = game.push;
      canvas.save();
      // while it kicks, its own back leg is left out of the picture and drawn moving instead
      if (kick != null) canvas.clipRect(const Rect.fromLTRB(0, 8.3, 3.7, 11), clipOp: ui.ClipOp.difference);
      canvas.drawImageRect(img, Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()), const Rect.fromLTWH(0, 0, 14.5, 11), Paint()..filterQuality = FilterQuality.medium);
      canvas.restore();
      canvas.restore();
      if (kick != null) _leg(canvas, x, y, kick);
      return;
    }
    final fur = Paint()..color = C.accent;
    final limb = Paint()
      ..color = C.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    // tail up and curled, swaying as it runs
    canvas.drawPath(
      Path()
        ..moveTo(x + 2, y + 5)
        ..quadraticBezierTo(x - 4, y + 5, x - (running ? 3 : 4.5), y + 12),
      limb,
    );
    // legs: stretched out in the air, stepping on the ground
    final step = game.y > 0 ? 2.0 : 0.5; // standing on the board
    for (final (hip, way) in const [(2.5, -1.0), (4.0, 1.0), (7.5, -1.0), (9.0, 1.0)]) {
      canvas.drawLine(Offset(x + hip, y + 4), Offset(x + hip + way * step, y + 0.7), limb);
    }
    canvas.drawOval(Rect.fromLTRB(x + 1, y + 2.5, x + 10.5, y + 8.5), fur);
    // head, with two pointed ears
    canvas.drawCircle(Offset(x + 10, y + 9), 3.4, fur);
    for (final ear in [x + 7.2, x + 10.4]) {
      canvas.drawPath(
        Path()
          ..moveTo(ear, y + 10.5)
          ..lineTo(ear + 0.9, y + 14.5)
          ..lineTo(ear + 2.8, y + 11.5)
          ..close(),
        fur,
      );
    }
    canvas.drawCircle(Offset(x + 11.3, y + 9.6), 0.7, Paint()..color = C.onAccent);
    final whisker = Paint()
      ..color = C.text
      ..strokeWidth = 0.3;
    canvas.drawLine(Offset(x + 12.5, y + 8), Offset(x + 16, y + 8.8), whisker);
    canvas.drawLine(Offset(x + 12.5, y + 7.5), Offset(x + 16, y + 6.8), whisker);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Scene old) => old.game != game || old.sprite != sprite;
}
