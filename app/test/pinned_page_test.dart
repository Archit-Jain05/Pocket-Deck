import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/edit/edit_pages.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/pinned_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  late DeckPage page;
  late List<DeckPage> changed;

  const steam = AppItem(id: 'a1', name: 'Steam', icon: 'i1');
  const chrome = AppItem(id: 'a2', name: 'Google Chrome', icon: 'i2');
  const discord = AppItem(id: 'a3', name: 'Discord', icon: 'i3');

  setUp(() {
    session = FakeSession();
    page = DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned');
    changed = [];
  });

  Widget pinned() => host(PinnedPage(session: session, page: page, onChanged: changed.add));

  testWidgets('tapping a pinned app sends Launch with its id', (tester) async {
    session.apps.value = [steam, chrome];
    page.tiles = [const AppTile('a2', 'Google Chrome')];
    await tester.pumpWidget(pinned());
    await tester.tap(find.text('Google Chrome'));
    expect((session.sent.whereType<Launch>().single).id, 'a2');
  });

  testWidgets('pinned tile for an app no longer on the laptop shows as unavailable and sends nothing', (tester) async {
    session.apps.value = [steam];
    page.tiles = [const AppTile('gone', 'Old Game')];
    await tester.pumpWidget(pinned());
    expect(find.text('Old Game · not on the laptop'), findsOneWidget);
    await tester.tap(find.text('Old Game · not on the laptop'));
    expect(session.sent.whereType<Launch>(), isEmpty);
  });

  testWidgets('asks the laptop for its apps when it has none', (tester) async {
    await tester.pumpWidget(pinned());
    expect(session.sent.whereType<AppsGet>(), hasLength(1));
  });

  testWidgets('pinning apps keeps the order they were picked in', (tester) async {
    session.apps.value = [steam, chrome, discord];
    await tester.pumpWidget(pinned());
    await tester.tap(find.text('Pin apps'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Steam'));
    await tester.tap(find.text('Discord'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(changed.single.tiles.map((t) => (t as AppTile).appId), ['a1', 'a3']);
    expect(find.text('Discord'), findsOneWidget); // back on the page, now pinned
  });

  testWidgets('the picker searches by name', (tester) async {
    session.apps.value = [steam, chrome, discord];
    await tester.pumpWidget(pinned());
    await tester.tap(find.text('Pin apps'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'chr');
    await tester.pump();
    expect(find.text('Google Chrome'), findsOneWidget);
    expect(find.text('Steam'), findsNothing);
  });

  group('editPages', () {
    Future<Layout?> open(WidgetTester tester, Layout layout, Future<void> Function() act) async {
      late Future<Layout?> result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) => TextButton(onPressed: () => result = editPages(context, layout), child: const Text('go'))),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await act();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      return result;
    }

    testWidgets('the stats page cannot be removed, others can', (tester) async {
      final result = await open(tester, Layout.initial(), () async {
        expect(find.byTooltip('Remove Game stats'), findsNothing);
        await tester.tap(find.byTooltip('Remove Pinned'));
        await tester.pump();
      });
      expect(result!.pages.map((p) => p.kind), [PageKind.windows, PageKind.stats]);
    });

    testWidgets('adding a custom page puts it at the end', (tester) async {
      final result = await open(tester, Layout.initial(), () async {
        await tester.tap(find.text('Add page'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Buttons'));
        await tester.pumpAndSettle();
      });
      expect(result!.pages.last.kind, PageKind.custom);
      expect(result.pages, hasLength(4));
    });

    testWidgets('renaming a page', (tester) async {
      final result = await open(tester, Layout.initial(), () async {
        await tester.tap(find.byTooltip('Rename Pinned'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'Games');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();
      });
      expect(result!.pages.first.title, 'Games');
    });

    testWidgets('the original layout is untouched until Done', (tester) async {
      final layout = Layout.initial();
      await tester.pumpWidget(MaterialApp(
        home: Builder(builder: (context) => TextButton(onPressed: () => editPages(context, layout), child: const Text('go'))),
      ));
      await tester.tap(find.text('go'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Remove Pinned'));
      await tester.pump();
      expect(layout.pages, hasLength(3));
    });
  });
}
