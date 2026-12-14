import 'package:flutter/widgets.dart';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/game_page.dart';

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
