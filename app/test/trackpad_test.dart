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
    (3, 'left', const Offset(-120, 0), 'alt+shift+tab'),
    (3, 'right', const Offset(120, 0), 'alt+tab'),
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

  testWidgets('a fourth finger landing late still makes it a four-finger swipe, once', (tester) async {
    final c = await open(tester);
    final fingers = [for (var i = 0; i < 3; i++) await tester.startGesture(c + Offset(60.0 * i - 90, 0), pointer: i + 1)];
    for (final f in fingers) {
      await f.moveBy(const Offset(-90, 0)); // already past the swipe distance
    }
    fingers.add(await tester.startGesture(c + const Offset(90, 0), pointer: 4));
    for (var step = 0; step < 3; step++) {
      for (final f in fingers) {
        await f.moveBy(const Offset(-40, 0));
      }
    }
    for (final f in fingers) {
      await f.up();
    }
    await tester.pump(wait);
    expect(keys(), ['ctrl+win+right']);
    expect(sent().where((m) => m.op != 'move'), isEmpty);
  });

  testWidgets('a swipe the system cancels still counts', (tester) async {
    final c = await open(tester);
    final fingers = [for (var i = 0; i < 3; i++) await tester.startGesture(c + Offset(60.0 * i - 90, 0), pointer: i + 1)];
    for (final f in fingers) {
      await f.moveBy(const Offset(120, 0));
    }
    for (final f in fingers) {
      await f.cancel();
    }
    await tester.pump(wait);
    expect(keys(), ['alt+tab']);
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
