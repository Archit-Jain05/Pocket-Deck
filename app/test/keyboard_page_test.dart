import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/pages/keyboard_page.dart';
import 'package:pocketdesk/protocol/msg.dart';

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

  testWidgets("the corner button swaps to the phone's keyboard, which types on the laptop", (tester) async {
    await show(tester);
    await tester.tap(find.byTooltip("Phone's keyboard"));
    await tester.pump();
    final box = find.byType(TextField);
    await tester.enterText(box, '\u200bHi!\n');
    expect(sent(), ['shift+h', 'i', 'shift+1', 'enter']);
    String preview() => tester.widget<TextField>(box).controller!.text;
    expect(preview(), '\u200b'); // Enter finished it
    session.sent.clear();
    await tester.enterText(box, '\u200bHi!');
    await tester.enterText(box, '\u200bHa');
    expect(sent(), ['shift+h', 'i', 'shift+1', 'backspace', 'backspace', 'a']);
    session.sent.clear();
    await tester.tap(find.byTooltip('Clear the preview'));
    expect(preview(), '\u200b');
    expect(sent(), isEmpty); // the laptop keeps its text
    await tester.enterText(box, ''); // Backspace past the start of the box
    await tester.enterText(box, '');
    expect(sent().toSet(), {'backspace'});
    await tester.tap(find.byTooltip('Laptop keys'));
    await tester.pump();
    expect(find.text('Q'), findsOneWidget);
  });

  testWidgets("only the phone's keyboard may be used upright", (tester) async {
    final asked = <List<dynamic>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') asked.add(call.arguments as List);
      return null;
    });
    await show(tester);
    await tester.tap(find.byTooltip("Phone's keyboard"));
    await tester.pump();
    expect(asked.last, contains('DeviceOrientation.portraitUp'));
    expect(session.typingOnPhone.value, isTrue);
    await tester.pumpWidget(const SizedBox()); // swiped to another page
    expect(asked.last, isNot(contains('DeviceOrientation.portraitUp')));
    expect(session.typingOnPhone.value, isFalse);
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
