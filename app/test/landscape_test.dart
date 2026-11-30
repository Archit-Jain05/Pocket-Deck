import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/main.dart';
import 'package:pocketdeck/pages/custom_page.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/pages/pinned_page.dart';
import 'package:pocketdeck/pages/tile.dart';
import 'package:pocketdeck/pages/windows_page.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  List<WinItem> windows(int n) => [for (var i = 1; i <= n; i++) win(i, 'Window $i')];
  List<Rect> tileRects(WidgetTester tester) => [for (final e in find.byType(DeckTile).evaluate()) tester.getRect(find.byWidget(e.widget))];

  group('the deck in landscape', () {
    testWidgets('ten tiles fit one screen, all the same size, with no scrolling', (tester) async {
      useLandscapePhone(tester);
      session.windows.value = windows(10);
      await tester.pumpWidget(host(DeckView(session: session, layout: Layout([DeckPage(id: 'w', kind: PageKind.windows, title: 'Windows')]))));
      final rects = tileRects(tester);
      expect(rects, hasLength(10));
      for (final r in rects) {
        expect(r.width, closeTo(rects.first.width, 0.01));
        expect(r.height, closeTo(rects.first.height, 0.01));
      }
      for (final r in rects) {
        expect(r.bottom, lessThanOrEqualTo(phoneLandscape.height));
        expect(r.right, lessThanOrEqualTo(phoneLandscape.width));
      }
      expect(rects.map((r) => r.top).toSet(), hasLength(2)); // two rows
      expect(find.descendant(of: find.byType(WindowsPage), matching: find.byType(Scrollable)), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('icons sit in the middle of their tiles', (tester) async {
      useLandscapePhone(tester);
      session.windows.value = windows(3);
      await tester.pumpWidget(host(WindowsPage(session: session)));
      final tile = tester.getRect(find.byType(DeckTile).first);
      final icon = tester.getRect(find.byType(LaptopIcon).first);
      expect(icon.center.dx, closeTo(tile.center.dx, 0.5));
    });

    testWidgets('more than ten windows: nine tiles and a "more" tile listing the rest', (tester) async {
      useLandscapePhone(tester);
      session.windows.value = windows(13);
      await tester.pumpWidget(host(WindowsPage(session: session)));
      expect(find.text('Window 9'), findsOneWidget);
      expect(find.text('Window 10'), findsNothing);
      await tester.tap(find.text('4 more'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Window 12'));
      expect((session.sent.single as WindowCmd).hwnd, 12);
    });

    testWidgets('a full pinned page has no Edit tile, and a long press edits', (tester) async {
      useLandscapePhone(tester);
      final apps = [for (var i = 1; i <= 10; i++) AppItem(id: 'a$i', name: 'App $i', icon: 'i$i')];
      session.apps.value = apps;
      final page = DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned', tiles: [for (final a in apps) AppTile(a.id, a.name)]);
      await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: (_) {})));
      expect(find.text('Edit'), findsNothing);
      await tester.longPress(find.text('App 1'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Pin apps ·'), findsOneWidget); // the picker
    });

    testWidgets('the app picker stops at ten', (tester) async {
      useLandscapePhone(tester);
      final apps = [for (var i = 1; i <= 11; i++) AppItem(id: 'a$i', name: 'App $i', icon: 'i$i')];
      session.apps.value = apps;
      final page = DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned');
      final changed = <DeckPage>[];
      await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: changed.add)));
      await tester.tap(find.text('Pin apps'));
      await tester.pumpAndSettle();
      for (var i = 1; i <= 11; i++) {
        await tester.scrollUntilVisible(find.text('App $i'), 100, scrollable: find.descendant(of: find.byType(ListView), matching: find.byType(Scrollable)));
        await tester.tap(find.text('App $i'));
        await tester.pump();
      }
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(changed.single.tiles, hasLength(10));
    });

    testWidgets('a full buttons page hides "Add a button" (the slider counts as two)', (tester) async {
      useLandscapePhone(tester);
      final page = DeckPage(id: 'c', kind: PageKind.custom, title: 'Stream', tiles: [
        for (var i = 0; i < 8; i++) const MediaTile('next'),
        const VolumeTile('slider'),
      ]);
      await tester.pumpWidget(host(CustomPage(session: session, page: page, onChanged: (_) {})));
      expect(find.text('Add a button'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the pairing pad fits a phone on its side', (tester) async {
      useLandscapePhone(tester);
      session.state.value = LinkState.pairing;
      await tester.pumpWidget(PocketDeck(session: session));
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('0')).bottom, lessThanOrEqualTo(phoneLandscape.height));
      expect(tester.getRect(find.text('Pair with the laptop')).bottom, lessThanOrEqualTo(phoneLandscape.height));
    });
  });
}
