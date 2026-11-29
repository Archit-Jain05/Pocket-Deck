import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  testWidgets('shows the first page of the layout, titled', (tester) async {
    final session = FakeSession();
    await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
    expect(find.text('Pinned'), findsOneWidget);
    expect(find.text('Pin apps'), findsOneWidget);
  });

  testWidgets('editing pages changes the deck and saves the layout', (tester) async {
    final session = FakeSession();
    await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
    await tester.tap(find.byTooltip('Edit pages'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove Pinned'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Windows'), findsOneWidget); // now the first page
    // Store.save writing the file is covered in layout_test; here, the store got the new layout.
    expect(session.store.layout!.pages.map((p) => p.kind), [PageKind.windows, PageKind.stats]);
  });

  group('stats and games', () {
    late FakeSession session;
    setUp(() => session = FakeSession()..state.value = LinkState.connected);

    Future<void> swipeTo(WidgetTester tester, int times) async {
      for (var i = 0; i < times; i++) {
        await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
        await tester.pumpAndSettle();
      }
    }

    List<bool> subs() => [for (final m in session.sent.whereType<StatsSub>()) m.on];

    testWidgets('a game starting switches to stats and back', (tester) async {
      await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
      session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(find.text('Game stats'), findsOneWidget);
      session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(find.text('Pinned'), findsOneWidget);
    });

    testWidgets('no jump back if you moved during the game', (tester) async {
      await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
      session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      await tester.fling(find.byType(PageView), const Offset(600, 0), 2000); // back to Windows
      await tester.pumpAndSettle();
      session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(find.text('Windows'), findsOneWidget);
    });

    testWidgets('stats_sub follows the stats page', (tester) async {
      await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
      expect(subs(), isEmpty);
      await swipeTo(tester, 2);
      expect(subs(), [true]);
      await tester.fling(find.byType(PageView), const Offset(600, 0), 2000);
      await tester.pumpAndSettle();
      expect(subs(), [true, false]);
    });

    testWidgets('stays subscribed through a game, and again after a reconnect', (tester) async {
      await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
      session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(subs(), [true]);
      session.state.value = LinkState.reconnecting;
      session.state.value = LinkState.connected;
      await tester.pump();
      expect(subs(), [true, true]);
      session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(subs().last, isFalse);
    });
  });

  testWidgets('a long press on the page dots opens the editor', (tester) async {
    await tester.pumpWidget(host(DeckView(session: FakeSession(), layout: Layout.initial())));
    await tester.longPress(find.byTooltip('Pages'));
    await tester.pumpAndSettle();
    expect(find.text('Add page'), findsOneWidget);
  });
}
