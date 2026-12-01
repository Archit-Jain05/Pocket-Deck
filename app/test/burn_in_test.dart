import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/look/burn_in.dart';

void main() {
  late int taps;
  late ValueNotifier<bool> gameOn;

  setUp(() {
    taps = 0;
    gameOn = ValueNotifier(false);
  });

  Widget guarded() => MaterialApp(
        home: BurnInGuard(
          keepBright: gameOn,
          idleScreen: const Center(child: Text('Idle clock')),
          child: Center(child: TextButton(key: const Key('tile'), onPressed: () => taps++, child: const Text('Tile'))),
        ),
      );

  Offset shift(WidgetTester tester) {
    final t = tester.widget<Transform>(find.byKey(const Key('burn-in-shift'))).transform.getTranslation();
    return Offset(t.x, t.y);
  }
  bool dimmed(WidgetTester tester) => find.byKey(const Key('burn-in-veil')).evaluate().isNotEmpty;

  testWidgets('after two idle minutes the screen dims', (tester) async {
    await tester.pumpWidget(guarded());
    await tester.pump(const Duration(seconds: 119));
    expect(dimmed(tester), isFalse);
    await tester.pump(const Duration(seconds: 2));
    expect(dimmed(tester), isTrue);
  });

  testWidgets('the idle screen covers everything; a touch only brings the deck back', (tester) async {
    await tester.pumpWidget(guarded());
    await tester.pump(const Duration(minutes: 3));
    await tester.tap(find.byKey(const Key('tile')), warnIfMissed: false);
    await tester.pump();
    expect(dimmed(tester), isFalse);
    expect(find.text('Idle clock'), findsNothing);
    expect(taps, 0); // it was hidden under the clock
    await tester.tap(find.byKey(const Key('tile')));
    expect(taps, 1);
  });

  testWidgets('after idling it shows the idle screen', (tester) async {
    await tester.pumpWidget(guarded());
    expect(find.text('Idle clock'), findsNothing);
    await tester.pump(const Duration(minutes: 3));
    expect(find.text('Idle clock'), findsOneWidget);
  });

  testWidgets('touching keeps it bright', (tester) async {
    await tester.pumpWidget(guarded());
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(seconds: 90));
      await tester.tap(find.byKey(const Key('tile')));
    }
    expect(dimmed(tester), isFalse);
  });

  testWidgets('no dimming while a game is on; it can dim again after', (tester) async {
    gameOn.value = true;
    await tester.pumpWidget(guarded());
    await tester.pump(const Duration(minutes: 10));
    expect(dimmed(tester), isFalse);
    gameOn.value = false;
    await tester.pump(const Duration(minutes: 3));
    expect(dimmed(tester), isTrue);
  });

  testWidgets('a game starting wakes a dimmed screen', (tester) async {
    await tester.pumpWidget(guarded());
    await tester.pump(const Duration(minutes: 3));
    gameOn.value = true;
    await tester.pump();
    expect(dimmed(tester), isFalse);
  });

  testWidgets('everything shifts a little each minute, never more than 2 px', (tester) async {
    await tester.pumpWidget(guarded());
    final seen = <Offset>{shift(tester)};
    for (var i = 0; i < 9; i++) {
      await tester.pump(const Duration(minutes: 1));
      final o = shift(tester);
      expect(o.dx.abs(), lessThanOrEqualTo(2));
      expect(o.dy.abs(), lessThanOrEqualTo(2));
      seen.add(o);
    }
    expect(seen.length, greaterThanOrEqualTo(8)); // it really moves around
  });
}
