import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/claude_page.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/pages/tile.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  ClaudeState chats(int n) => ClaudeState([for (var i = 1; i <= n; i++) ClaudeSession(id: 's$i', name: 'Chat $i')]);

  Future<void> show(WidgetTester tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(ClaudePage(session: session)));
  }

  testWidgets('asks the laptop for sessions while showing, and stops after', (tester) async {
    await show(tester);
    expect({for (final s in session.sent.whereType<WidgetSub>()) (s.widget, s.on)}, {('claude', true)});
    session.sent.clear();
    await tester.pumpWidget(const SizedBox());
    expect({for (final s in session.sent.whereType<WidgetSub>()) (s.widget, s.on)}, {('claude', false)});
  });

  testWidgets('accounts are not on this page', (tester) async {
    session.widgets.ai.value = const AiLimits(available: true, accounts: [AiAccount(number: 2, name: 'alex', active: false)]);
    session.widgets.claude.value = chats(1);
    await show(tester);
    expect(find.text('alex'), findsNothing);
  });

  testWidgets('a tile reopens its session; its corner button starts a new one there', (tester) async {
    session.widgets.claude.value = chats(2);
    await show(tester);
    await tester.tap(find.text('Chat 2'));
    await tester.pump();
    await tester.tap(find.byTooltip('New session in the same folder as Chat 1'));
    await tester.pump();
    expect([for (final s in session.sent.whereType<ClaudeStart>()) (s.id, s.resume)], [('s2', true), ('s1', false)]);
  });

  testWidgets('an open session is outlined; tapping it goes to it, and its × closes it after asking', (tester) async {
    session.widgets.claude.value = const ClaudeState([ClaudeSession(id: 's1', name: 'Chat 1', open: true), ClaudeSession(id: 's2', name: 'Chat 2')]);
    await show(tester);
    final tiles = tester.widgetList<DeckTile>(find.byType(DeckTile)).toList();
    expect([for (final t in tiles) t.active], [true, false]);
    expect(find.byTooltip('Close Chat 2'), findsNothing); // only an open one can be closed

    await tester.tap(find.text('Chat 1'));
    await tester.pump();
    expect(find.text('Switching to Chat 1 on the laptop'), findsOneWidget);
    expect(session.sent.whereType<ClaudeStart>().single.resume, isTrue); // the laptop goes to it rather than opening another

    await tester.tap(find.byTooltip('Close Chat 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(session.sent.whereType<ClaudeClose>(), isEmpty);

    await tester.tap(find.byTooltip('Close Chat 1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Close it'));
    await tester.pumpAndSettle();
    expect(session.sent.whereType<ClaudeClose>().single.id, 's1');
    // A new one in the same folder is still a tap away, in the other corner.
    expect(find.byTooltip('New session in the same folder as Chat 1'), findsOneWidget);
  });

  testWidgets('two rows fill the page and every other session scrolls into view', (tester) async {
    session.widgets.claude.value = chats(40);
    await show(tester);
    expect(tester.getRect(find.text('Chat 10')).bottom, lessThanOrEqualTo(phoneLandscape.height));
    expect(find.text('Chat 11').hitTestable(), findsNothing);
    await tester.scrollUntilVisible(find.text('Chat 40'), 150, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.text('Chat 40')); // built a little before it's on screen
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chat 40'));
    await tester.pump();
    expect(session.sent.whereType<ClaudeStart>().single.id, 's40');
  });

  testWidgets("shows what the laptop turned down", (tester) async {
    session.widgets.claude.value = chats(1);
    await show(tester);
    session.widgets.take(const ErrorMsg('Windows Terminal isn’t installed.'));
    await tester.pump();
    expect(find.text('Windows Terminal isn’t installed.'), findsOneWidget);
  });

  // The deck's title bar takes its share, and phones differ in height and text size.
  for (final (size, scale) in [(const Size(891, 411), 1.0), (const Size(832, 384), 1.0), (const Size(780, 360), 1.3)]) {
    testWidgets('long names fit the deck on a ${size.height.round()} high screen at text size $scale', (tester) async {
      tester.view.physicalSize = size * tester.view.devicePixelRatio;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      session.widgets.claude.value = ClaudeState([for (var i = 1; i <= 12; i++) ClaudeSession(id: 's$i', name: 'A session with a very long name that goes on and on $i')]);
      await tester.pumpWidget(host(DeckView(session: session, layout: Layout([DeckPage(id: 'c', kind: PageKind.claude, title: 'Claude Code')]))));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('no sessions says so', (tester) async {
    session.widgets.claude.value = const ClaudeState([]);
    await show(tester);
    expect(find.textContaining('No Claude Code sessions'), findsOneWidget);
  });

  test('the page can be saved in a layout', () {
    final layout = Layout([DeckPage(id: 'c', kind: PageKind.claude, title: 'Claude Code')]);
    expect(Layout.fromJson(layout.toJson()).pages.single.kind, PageKind.claude);
  });
}
