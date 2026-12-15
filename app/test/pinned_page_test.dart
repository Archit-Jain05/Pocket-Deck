import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/edit/edit_pages.dart';
import 'package:pocketdesk/layout.dart';
import 'package:pocketdesk/pages/pinned_page.dart';
import 'package:pocketdesk/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  late DeckPage page;
  late List<DeckPage> changed;

  const steam = AppItem(id: 'a1', name: 'Steam', icon: 'i1');
  const chrome = AppItem(id: 'a2', name: 'Google Chrome', icon: 'i2');
  const discord = AppItem(id: 'a3', name: 'Discord', icon: 'i3');

  setUp(() {
    session = FakeSession()..store.showAppLabels.value = true; // these tests find apps by name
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

  testWidgets('the picker asks the laptop for a fresh list every time it opens', (tester) async {
    session.apps.value = [steam]; // an old list: apps installed since must still show up
    await tester.pumpWidget(pinned());
    session.sent.clear();
    await tester.tap(find.byTooltip('Pin an app here').first);
    await tester.pumpAndSettle();
    expect(session.sent.whereType<AppsGet>(), hasLength(1));
  });

  String? idAt(int i) => switch (changed.last.tiles[i]) { AppTile(:final appId) => appId, _ => null };

  testWidgets('empty spots up to ten show as placeholders', (tester) async {
    session.apps.value = [steam, chrome];
    page.tiles = [const AppTile('a1', 'Steam'), const AppTile('a2', 'Google Chrome')];
    await tester.pumpWidget(pinned());
    expect(find.byTooltip('Pin an app here'), findsNWidgets(8));
  });

  testWidgets('tapping a placeholder pins the chosen app in that spot', (tester) async {
    session.apps.value = [steam, chrome, discord];
    page.tiles = [const AppTile('a1', 'Steam')];
    await tester.pumpWidget(pinned());
    await tester.tap(find.byTooltip('Pin an app here').at(1)); // the third cell
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discord'));
    await tester.pumpAndSettle();
    expect(idAt(0), 'a1');
    expect(changed.last.tiles[1], isA<EmptyTile>());
    expect(idAt(2), 'a3');
    expect(find.text('Discord'), findsOneWidget); // back on the page, pinned
  });

  testWidgets('removing an app (edit mode x) leaves its spot empty and the others in place', (tester) async {
    session.apps.value = [steam, chrome, discord];
    page.tiles = [const AppTile('a1', 'Steam'), const AppTile('a2', 'Google Chrome'), const AppTile('a3', 'Discord')];
    await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: changed.add, editing: ValueNotifier(true))));
    await tester.tap(find.byTooltip('Remove Google Chrome'));
    await tester.pump();
    expect(idAt(0), 'a1');
    expect(changed.last.tiles[1], isA<EmptyTile>());
    expect(idAt(2), 'a3');
  });

  testWidgets('a long press opens no menu', (tester) async {
    session.apps.value = [steam];
    page.tiles = [const AppTile('a1', 'Steam')];
    await tester.pumpWidget(pinned());
    await tester.longPress(find.text('Steam'));
    await tester.pumpAndSettle();
    expect(find.text('Change app'), findsNothing);
    expect(find.text('Remove'), findsNothing);
  });

  testWidgets('a long press on an app opens the edit mode, without launching it', (tester) async {
    session.apps.value = [steam, chrome];
    page.tiles = [const AppTile('a1', 'Steam'), const AppTile('a2', 'Google Chrome')];
    final editing = ValueNotifier(false);
    await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: changed.add, editing: editing)));
    expect(editing.value, isFalse);
    final g = await tester.startGesture(tester.getCenter(find.text('Google Chrome')));
    await tester.pump(const Duration(milliseconds: 900)); // a little longer than the usual half second
    await g.up();
    await tester.pumpAndSettle();
    expect(editing.value, isTrue);
    expect(find.byTooltip('Remove Google Chrome'), findsOneWidget); // the x's are showing
    expect(session.sent.whereType<Launch>(), isEmpty);
  });

  testWidgets('in edit mode, an x removes an app and a tap swaps it', (tester) async {
    session.apps.value = [steam, chrome, discord];
    page.tiles = [const AppTile('a1', 'Steam'), const AppTile('a2', 'Google Chrome')];
    final editing = ValueNotifier(false);
    await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: changed.add, editing: editing)));
    expect(find.byTooltip('Remove Steam'), findsNothing);
    editing.value = true;
    await tester.pump();
    await tester.tap(find.byTooltip('Remove Google Chrome'));
    await tester.pump();
    expect(changed.last.tiles, hasLength(1)); // trailing empty spot not kept
    await tester.tap(find.text('Steam'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discord'));
    await tester.pumpAndSettle();
    expect(idAt(0), 'a3');
    expect(session.sent.whereType<Launch>(), isEmpty); // editing taps don't launch
  });

  group('reordering in edit mode', () {
    Future<void> dragOnto(WidgetTester tester, Finder from, Finder to) async {
      final g = await tester.startGesture(tester.getCenter(from));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100)); // long press, then drag
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
      await g.moveTo(tester.getCenter(to));
      await tester.pump();
      await g.up();
      await tester.pumpAndSettle();
    }

    testWidgets('dragging an app onto another swaps them', (tester) async {
      session.apps.value = [steam, chrome, discord];
      page.tiles = [const AppTile('a1', 'Steam'), const AppTile('a2', 'Google Chrome')];
      await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: changed.add, editing: ValueNotifier(true))));
      await dragOnto(tester, find.text('Steam'), find.text('Google Chrome'));
      expect([idAt(0), idAt(1)], ['a2', 'a1']);
      expect(session.sent.whereType<Launch>(), isEmpty);
    });

    testWidgets('dragging an app onto an empty spot moves it there', (tester) async {
      session.apps.value = [steam, chrome, discord];
      page.tiles = [const AppTile('a1', 'Steam')];
      await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: changed.add, editing: ValueNotifier(true))));
      await dragOnto(tester, find.text('Steam'), find.byTooltip('Pin an app here').at(2)); // the fourth spot
      expect(changed.last.tiles, hasLength(4));
      expect(changed.last.tiles.take(3), everyElement(isA<EmptyTile>()));
      expect(idAt(3), 'a1');
    });

    testWidgets('outside edit mode, apps stay put', (tester) async {
      session.apps.value = [steam, chrome, discord];
      page.tiles = [const AppTile('a1', 'Steam'), const AppTile('a2', 'Google Chrome')];
      await tester.pumpWidget(pinned());
      await dragOnto(tester, find.text('Steam'), find.text('Google Chrome'));
      expect(changed, isEmpty);
    });
  });

  testWidgets('the picker searches by name', (tester) async {
    session.apps.value = [steam, chrome, discord];
    await tester.pumpWidget(pinned());
    await tester.tap(find.byTooltip('Pin an app here').first);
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
      expect(result!.pages.map((p) => p.kind), [PageKind.windows, PageKind.stats, PageKind.media]);
    });

    testWidgets('adding a custom page puts it at the end, ahead of Now playing', (tester) async {
      final result = await open(tester, Layout.initial(), () async {
        await tester.tap(find.text('Add page'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Buttons'));
        await tester.pumpAndSettle();
      });
      expect(result!.pages[result.pages.length - 2].kind, PageKind.custom);
      expect(result.pages, hasLength(5));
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
      expect(layout.pages, hasLength(4));
    });
  });
}
