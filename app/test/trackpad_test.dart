import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/pages/trackpad.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  List<MouseCmd> sent() => session.sent.whereType<MouseCmd>().toList();
  List<String> ops() => [for (final m in sent()) m.op];
  const wait = Duration(milliseconds: 400);

  Future<Offset> open(WidgetTester tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(MaterialApp(home: TrackpadScreen(session: session)));
    return tester.getCenter(find.byKey(const Key('pad')));
  }

  testWidgets('one finger moves the pointer', (tester) async {
    final c = await open(tester);
    final g = await tester.startGesture(c);
    await g.moveBy(const Offset(40, 0));
    await g.moveBy(const Offset(0, -20));
    await tester.pump(const Duration(milliseconds: 20));
    await g.up();
    await tester.pump(wait);
    expect(ops().toSet(), {'move'});
    expect(sent().fold(0, (n, m) => n + m.dx), greaterThanOrEqualTo(40));
    expect(sent().fold(0, (n, m) => n + m.dy), lessThan(0));
  });

  testWidgets('a tap clicks left; a two-finger tap clicks right', (tester) async {
    final c = await open(tester);
    await tester.tapAt(c);
    await tester.pump(wait);
    expect(ops(), ['left']);
    session.sent.clear();
    final a = await tester.startGesture(c, pointer: 1);
    final b = await tester.startGesture(c + const Offset(60, 0), pointer: 2);
    await a.up();
    await b.up();
    await tester.pump(wait);
    expect(ops(), ['right']);
  });

  testWidgets('two fingers dragging scroll, and do not move or click', (tester) async {
    final c = await open(tester);
    final a = await tester.startGesture(c, pointer: 1);
    final b = await tester.startGesture(c + const Offset(60, 0), pointer: 2);
    for (var i = 0; i < 4; i++) {
      await a.moveBy(const Offset(0, -20));
      await b.moveBy(const Offset(0, -20));
    }
    await tester.pump(const Duration(milliseconds: 20));
    await a.up();
    await b.up();
    await tester.pump(wait);
    expect(ops().toSet(), {'scroll'});
    expect(sent().fold(0, (n, m) => n + m.dy), lessThan(0)); // fingers up: the page goes down
  });

  testWidgets('tap, then touch again and drag, holds the button while moving', (tester) async {
    final c = await open(tester);
    await tester.tapAt(c);
    await tester.pump(const Duration(milliseconds: 80));
    final g = await tester.startGesture(c);
    await g.moveBy(const Offset(40, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await g.up();
    await tester.pump(wait);
    expect(ops().first, 'left');
    expect(ops()[1], 'down');
    expect(ops().last, 'up');
    expect(ops(), contains('move'));
  });

  testWidgets('leaving mid-drag releases the button', (tester) async {
    final c = await open(tester);
    await tester.tapAt(c);
    await tester.pump(const Duration(milliseconds: 80));
    final g = await tester.startGesture(c);
    await g.moveBy(const Offset(40, 0));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(wait);
    expect(ops().last, 'up');
    await g.up();
  });

  testWidgets('there are no click buttons', (tester) async {
    await open(tester);
    expect(find.text('Left'), findsNothing);
    expect(find.text('Right'), findsNothing);
  });

  /// [n] fingers down side by side, all moved by [by] in four steps, then lifted.
  Future<void> swipe(WidgetTester tester, Offset c, int n, Offset by) async {
    final fingers = [for (var i = 0; i < n; i++) await tester.startGesture(c + Offset(60.0 * i - 90, 0), pointer: i + 1)];
    for (var step = 0; step < 4; step++) {
      for (final f in fingers) {
        await f.moveBy(by / 4);
      }
    }
    for (final f in fingers) {
      await f.up();
    }
    await tester.pump(wait);
  }

  List<String> keys() => [for (final k in session.sent.whereType<Keys>()) k.combo];

  for (final (n, name, by, combo) in [
    (3, 'up', const Offset(0, -120), 'win+tab'),
    (3, 'down', const Offset(0, 120), 'win+d'),
    (4, 'up', const Offset(0, -120), 'win+tab'),
    (4, 'down', const Offset(0, 120), 'win+d'),
    (4, 'left', const Offset(-120, 0), 'ctrl+win+right'),
    (4, 'right', const Offset(120, 0), 'ctrl+win+left'),
  ]) {
    testWidgets('$n-finger swipe $name presses $combo once, and nothing else', (tester) async {
      final c = await open(tester);
      await swipe(tester, c, n, by);
      expect(keys(), [combo]);
      expect(sent(), isEmpty);
    });
  }

  group('three fingers sideways: the window switcher', () {
    List<(String, int)> switching() => [for (final m in sent()) (m.op, m.dx)];

    Future<List<TestGesture>> three(WidgetTester tester) async {
      final c = await open(tester);
      return [for (var i = 0; i < 3; i++) await tester.startGesture(c + Offset(60.0 * i - 90, 0), pointer: i + 1)];
    }

    Future<void> slide(List<TestGesture> fingers, double dx) async {
      for (final f in fingers) {
        await f.moveBy(Offset(dx, 0));
      }
    }

    for (final (name, dx, step) in [('right', 120.0, 1), ('left', -120.0, -1)]) {
      testWidgets('opens it going $name while the fingers are still down, and lifting picks', (tester) async {
        final fingers = await three(tester);
        await slide(fingers, dx / 2);
        await slide(fingers, dx / 2);
        expect(switching().first, ('switch', step)); // already on screen
        expect(ops(), isNot(contains('switch_end')));
        for (final f in fingers) {
          await f.up();
        }
        await tester.pump(wait);
        expect(switching().last, ('switch_end', 0));
        expect(ops().where((o) => o == 'switch_end'), hasLength(1));
        expect(keys(), isEmpty);
      });
    }

    testWidgets('sliding further moves along, and sliding back goes back', (tester) async {
      final fingers = await three(tester);
      for (var i = 0; i < 8; i++) {
        await slide(fingers, 30); // 240 px: open, then two more windows
      }
      expect(switching(), [('switch', 1), ('switch', 1), ('switch', 1)]);
      for (var i = 0; i < 4; i++) {
        await slide(fingers, -30); // 120 px back: more than one window's worth
      }
      expect(switching().last, ('switch', -1));
      for (final f in fingers) {
        await f.up();
      }
      await tester.pump(wait);
    });

    testWidgets('a late fourth finger closes it again and switches desktop', (tester) async {
      final fingers = await three(tester);
      await slide(fingers, -90);
      fingers.add(await tester.startGesture(tester.getCenter(find.byKey(const Key('pad'))) + const Offset(90, 0), pointer: 4));
      for (var i = 0; i < 3; i++) {
        await slide(fingers, -40);
      }
      for (final f in fingers) {
        await f.up();
      }
      await tester.pump(wait);
      expect(ops(), ['switch', 'switch_cancel']);
      expect(keys(), ['ctrl+win+right']);
    });

    testWidgets('a cancelled touch or leaving the screen lets go of it', (tester) async {
      var fingers = await three(tester);
      await slide(fingers, 120);
      for (final f in fingers) {
        await f.cancel();
      }
      await tester.pump(wait);
      expect(ops().last, 'switch_end');
      session.sent.clear();
      fingers = await three(tester);
      await slide(fingers, 120);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(wait);
      expect(ops().last, 'switch_end');
    });
  });

  for (final (n, combo) in [(3, 'win+s'), (4, 'win+n')]) {
    testWidgets('a $n-finger tap presses $combo', (tester) async {
      final c = await open(tester);
      await swipe(tester, c, n, Offset.zero);
      expect(keys(), [combo]);
      expect(sent(), isEmpty);
    });
  }

  for (final (name, apart, sign) in [('spreading', 80.0, 1), ('pinching', -80.0, -1)]) {
    testWidgets('$name two fingers zooms', (tester) async {
      final c = await open(tester);
      final a = await tester.startGesture(c - const Offset(80, 0), pointer: 1);
      final b = await tester.startGesture(c + const Offset(80, 0), pointer: 2);
      for (var i = 0; i < 4; i++) {
        await a.moveBy(Offset(-apart / 4, 0));
        await b.moveBy(Offset(apart / 4, 0));
      }
      await tester.pump(const Duration(milliseconds: 20));
      await a.up();
      await b.up();
      await tester.pump(wait);
      expect(ops().toSet(), {'zoom'});
      expect(sent().fold(0, (n, m) => n + m.dy).sign, sign);
    });
  }

  testWidgets('the title bar button opens the trackpad on every page, and it closes', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
    await tester.tap(find.byTooltip('Trackpad'));
    await tester.pumpAndSettle();
    expect(find.byType(TrackpadScreen), findsOneWidget);
    await tester.tap(find.byTooltip('Close trackpad'));
    await tester.pumpAndSettle();
    expect(find.byType(TrackpadScreen), findsNothing);
  });
}
