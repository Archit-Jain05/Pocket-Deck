import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/main.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  var clicks = 0;
  late FakeSession session;

  Future<void> open(WidgetTester tester) async {
    clicks = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), (_) async {
      clicks++;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), null));
    useLandscapePhone(tester);
    session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
  }

  /// Taps, and says how many clicks that gave.
  Future<int> tap(WidgetTester tester, Finder what) async {
    final before = clicks;
    await tester.tap(what);
    await tester.pumpAndSettle();
    return clicks - before;
  }

  testWidgets('every kind of button clicks once', (tester) async {
    await open(tester);
    expect(await tap(tester, find.byTooltip('Pin an app here').first), 1); // an empty tile
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();
    expect(await tap(tester, find.byTooltip('Go to Taskbar')), 1); // a page icon
    expect(await tap(tester, find.byTooltip('Edit pages')), 1); // a title bar button
    await tester.scrollUntilVisible(find.text('Add page'), 100, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(await tap(tester, find.text('Add page')), 1); // a text button
    expect(await tap(tester, find.text('Clock')), 1); // a list row
    await tester.scrollUntilVisible(find.byType(Switch), -100, scrollable: find.byType(Scrollable).last);
    await tester.pumpAndSettle();
    expect(await tap(tester, find.byType(Switch)), 1); // a switch
    expect(await tap(tester, find.text('Show app names on pinned tiles')), 1); // its row
    expect(await tap(tester, find.text('Done')), 1);
  });

  testWidgets('a long press clicks once', (tester) async {
    await open(tester);
    await tester.longPress(find.byTooltip('Pages'));
    await tester.pumpAndSettle();
    expect(clicks, 1);
  });

  testWidgets('swiping between pages does not click', (tester) async {
    await open(tester);
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    expect(clicks, 0);
  });
}
