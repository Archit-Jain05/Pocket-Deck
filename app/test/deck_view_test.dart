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
    expect(find.byTooltip('Pin an app here'), findsNWidgets(10));
  });

  testWidgets('a small pencil on pinned pages only turns on editing', (tester) async {
    final session = FakeSession()..apps.value = const [AppItem(id: 'a1', name: 'Steam', icon: 'i')];
    final layout = Layout.initial()..pages.first.tiles = [const AppTile('a1', 'Steam')];
    await tester.pumpWidget(host(DeckView(session: session, layout: layout)));
    expect(find.byTooltip('Remove Steam'), findsNothing);
    await tester.tap(find.byTooltip('Edit pinned apps'));
    await tester.pump();
    expect(find.byTooltip('Remove Steam'), findsOneWidget);
    await tester.tap(find.byTooltip('Done editing'));
    await tester.pump();
    expect(find.byTooltip('Remove Steam'), findsNothing);
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Edit pinned apps'), findsNothing); // the Taskbar page
  });

  testWidgets('the page title is centred', (tester) async {
    await tester.pumpWidget(host(DeckView(session: FakeSession(), layout: Layout.initial())));
    final screen = tester.getRect(find.byType(DeckView));
    expect(tester.getCenter(find.text('Pinned')).dx, closeTo(screen.center.dx, 1));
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
    expect(find.text('Taskbar'), findsOneWidget); // now the first page
    // Store.save writing the file is covered in layout_test; here, the store got the new layout.
    expect(session.store.layout!.pages.map((p) => p.kind), [PageKind.windows, PageKind.stats, PageKind.media]);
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
      expect(find.text('Taskbar'), findsOneWidget);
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

  testWidgets('an icon per page in the title bar jumps straight to it', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(DeckView(session: FakeSession(), layout: Layout.initial())));
    expect(find.byTooltip('Go to Now playing'), findsNothing); // nothing is playing
    await tester.tap(find.byTooltip('Go to Game stats'));
    await tester.pumpAndSettle();
    expect(find.text('Game stats'), findsOneWidget);
    await tester.tap(find.byTooltip('Go to Pinned'));
    await tester.pumpAndSettle();
    expect(find.text('Pinned'), findsOneWidget);
  });

  testWidgets('picking a page by its icon counts as moving: a game ending leaves you there', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession();
    await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
    session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Go to Taskbar'));
    await tester.pumpAndSettle();
    session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
    await tester.pumpAndSettle();
    expect(find.text('Taskbar'), findsOneWidget);
  });

  testWidgets('every page icon fits beside the title on a phone', (tester) async {
    useLandscapePhone(tester);
    final layout = Layout([for (final k in PageKind.values) DeckPage(id: k.name, kind: k, title: k == PageKind.pinned ? 'Claude Code and more' : k.name)]);
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(host(DeckView(session: session, layout: layout)));
    final title = tester.getRect(find.text('Claude Code and more'));
    for (final p in layout.pages.where((p) => p.kind != PageKind.media)) {
      final icon = find.byTooltip('Go to ${p.title}');
      expect(icon.hitTestable(), findsOneWidget);
      expect(tester.getRect(icon).right, lessThanOrEqualTo(title.left));
    }
    expect(tester.takeException(), isNull);
  });
}

