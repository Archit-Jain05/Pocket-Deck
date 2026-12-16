import 'package:flutter/widgets.dart';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/pages/game_page.dart';

import 'fake_session.dart';

void main() {
  void run(CatHop game, double seconds) {
    for (var i = 0; i < seconds * 100; i++) {
      game.step(0.01, 200);
    }
  }

  CatHop facing(ThingKind kind) => CatHop(Random(1))
    ..step(0, 200)
    ..things.clear()
    ..things.add(Thing(kind, CatHop.runnerX + 30));

  test('a jump goes up and comes down', () {
    final game = CatHop()..jump();
    run(game, 0.2);
    expect(game.y, greaterThan(10));
    run(game, 0.6);
    expect(game.y, 0);
  });

  test('running into a mug ends the run; jumping it does not', () {
    final into = facing(ThingKind.mug);
    run(into, 0.6);
    expect(into.over, isTrue);
    final jumped = facing(ThingKind.mug);
    run(jumped, 0.15);
    jumped.jump();
    run(jumped, 0.7);
    expect(jumped.over, isFalse);
  });

  test('a lamp is only passed by ducking', () {
    final standing = facing(ThingKind.lamp);
    run(standing, 0.8);
    expect(standing.over, isTrue);
    final jumping = facing(ThingKind.lamp);
    run(jumping, 0.15);
    jumping.jump();
    run(jumping, 0.7);
    expect(jumping.over, isTrue);
    final ducking = facing(ThingKind.lamp)..duck = true;
    run(ducking, 0.8);
    expect(ducking.over, isFalse);
  });

  test('it gets faster the longer the run', () {
    final game = CatHop();
    for (var i = 0; i < 1000; i++) {
      game
        ..things.clear()
        ..step(0.01, 200);
    }
    expect(game.speed, greaterThan(90));
  });

  /// Seconds between one thing and the next, over a long run that never crashes.
  List<double> gaps(CatHop game) {
    final out = <double>[];
    for (var i = 0; i < 6000; i++) {
      game.step(0.01, 200);
      game.over = false;
      if (game.things.length == 2) {
        out.add((game.things[1].x - game.things[0].x) / game.speed);
        game.things.removeAt(0);
      }
    }
    return out;
  }

  test('light from 1500, dark again from 2000, closer from 2500', () {
    expect((CatHop()..distance = 14990).light, isFalse);
    expect((CatHop()..distance = 15000).light, isTrue);
    expect((CatHop()..distance = 20000).light, isFalse);
    expect((CatHop()..distance = 24990).level, 1);
    expect((CatHop()..distance = 25000).level, 2);
  });

  test('the swapping stops at 4000', () {
    final game = CatHop()..distance = 40000;
    for (var i = 0; i < 400; i++) {
      game
        ..things.clear()
        ..step(0.01, 200);
      expect(game.light, isFalse);
    }
  });

  test('the cat kicks off now and then, but not in the air or ducking', () {
    final game = CatHop()..things.clear();
    var kicks = 0, was = false;
    for (var i = 0; i < 540; i++) {
      game
        ..things.clear()
        ..step(0.01, 200);
      if (game.push != null && !was) kicks++;
      was = game.push != null;
    }
    expect(kicks, 3);
    game.duck = true;
    expect(game.push, isNull);
  });

  test('from 3000 light and dark swap every second', () {
    final game = CatHop()..distance = 30000;
    void play(double seconds) {
      for (var i = 0; i < seconds * 100; i++) {
        game
          ..things.clear()
          ..step(0.01, 200);
      }
    }

    play(0.5);
    for (var second = 0; second < 6; second++) {
      expect(game.light, second.isEven, reason: 'second $second');
      expect(game.tone, second.isEven ? greaterThan(0.95) : lessThan(0.05));
      play(1);
    }
  });

  test('the board flips once over a jump and lies flat again', () {
    final game = CatHop()..step(0, 200);
    expect(game.flip, 0);
    game.jump();
    run(game, 0.32);
    expect(game.flip, closeTo(0.5, 0.05));
    game.things.clear();
    run(game, 0.6);
    expect(game.flip, 0);
  });

  test('higher up it is faster and things come closer, never impossibly', () {
    final dark = CatHop(Random(3)), light = CatHop(Random(3))..distance = 31000..speed = 120;
    final before = gaps(dark), after = gaps(light);
    double mean(List<double> v) => v.reduce((x, y) => x + y) / v.length;
    expect(dark.level, greaterThanOrEqualTo(0));
    expect(light.level, greaterThanOrEqualTo(1));
    expect(CatHop().tone, 0);
    expect(mean(after), lessThan(mean(before)));
    expect(after.reduce(min), greaterThan(0.7)); // a jump lasts 0.63 s
  });

  testWidgets('a crash offers Restart, and beating the best score is celebrated', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession()..store.gameBest = 1;
    await tester.pumpWidget(host(GamePage(session: session)));
    await tester.tap(find.text('Cat Hop: tap to jump'), warnIfMissed: false);
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.text('New high score!'), findsOneWidget);
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50)); // never jumping: it hits something
    }
    expect(find.textContaining('Bonk!'), findsOneWidget);
    expect(session.store.gameBest, greaterThan(1));
    await tester.tap(find.text('Restart'));
    await tester.pump();
    expect(find.text('Restart'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
