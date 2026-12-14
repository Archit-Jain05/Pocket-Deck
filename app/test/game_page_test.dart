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

  test('a plane passes over a runner who stays down', () {
    final game = facing(ThingKind.plane);
    run(game, 0.8);
    expect(game.over, isFalse);
  });

  testWidgets('a tap starts, and the best score is kept', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession();
    await tester.pumpWidget(host(GamePage(session: session)));
    await tester.tap(find.text('Cat Hop: tap to jump'));
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 50)); // never jumping: it hits something
    }
    expect(find.text('Bonk! Tap to run again'), findsOneWidget);
    expect(session.store.gameBest, greaterThan(0));
  });
}
