import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/keyboard_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  Future<void> show(WidgetTester tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(KeyboardPage(session: session)));
  }

  List<String> sent() => [for (final k in session.sent.whereType<Keys>()) k.combo];

  testWidgets('a key presses that key', (tester) async {
    await show(tester);
    await tester.tap(find.text('Q'));
    await tester.tap(find.text('Enter'));
    expect(sent(), ['q', 'enter']);
  });

  testWidgets('modifiers wait for the next key, then let go', (tester) async {
    await show(tester);
    await tester.tap(find.text('Ctrl').first);
    await tester.tap(find.text('Shift').first);
    await tester.pump();
    expect(sent(), isEmpty);
    expect(find.text('!'), findsOneWidget); // the number row shows what Shift gives
    await tester.tap(find.text('Esc'));
    await tester.tap(find.text('Esc'));
    expect(sent(), ['ctrl+shift+esc', 'esc']);
  });

  testWidgets('Win twice opens Start', (tester) async {
    await show(tester);
    await tester.tap(find.text('Win'));
    await tester.tap(find.text('Win'));
    expect(sent(), ['win']);
  });

  testWidgets('swiping up shows the numpad', (tester) async {
    await show(tester);
    expect(find.text('Num'), findsNothing);
    await tester.fling(find.text('G'), const Offset(0, -300), 2000);
    await tester.pumpAndSettle();
    await tester.tap(find.text('7'));
    expect(sent(), ['num7']);
  });

  testWidgets('holding Backspace repeats it', (tester) async {
    await show(tester);
    final g = await tester.startGesture(tester.getCenter(find.text('Backspace')));
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pump(const Duration(milliseconds: 200));
    await g.up();
    expect(sent().length, greaterThan(2));
    expect(sent().toSet(), {'backspace'});
  });
}
