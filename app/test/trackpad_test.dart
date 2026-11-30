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

  testWidgets('the click buttons click', (tester) async {
    await open(tester);
    await tester.tap(find.text('Left'));
    await tester.tap(find.text('Right'));
    await tester.pump(wait);
    expect(ops(), ['left', 'right']);
  });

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
