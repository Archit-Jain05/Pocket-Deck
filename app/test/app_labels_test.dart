import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/edit/edit_pages.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/pinned_page.dart';
import 'package:pocketdeck/pages/tile.dart';
import 'package:pocketdeck/pages/windows_page.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  late DeckPage page;

  setUp(() {
    session = FakeSession()..apps.value = const [AppItem(id: 'a1', name: 'Steam', icon: 'i1')];
    page = DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned', tiles: [const AppTile('a1', 'Steam')]);
  });

  test('app names on pinned tiles are off unless chosen, and the choice is kept', () async {
    final dir = await Directory.systemTemp.createTemp('deck');
    final store = Store(File('${dir.path}/s.json'));
    expect(store.showAppLabels.value, isFalse);
    store.showAppLabels.value = true;
    await store.save();
    expect((await Store.load(store.file)).showAppLabels.value, isTrue);
    await dir.delete(recursive: true);
  });

  testWidgets('with names hidden, a pinned tile is a bigger icon, still named for screen readers', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: (_) {})));
    expect(find.text('Steam'), findsNothing);
    expect(find.bySemanticsLabel('Steam'), findsOneWidget);
    expect(tester.getRect(find.byType(LaptopIcon)).width, greaterThan(48)); // drawn 1.5x+ the 32 px it has with a label
    await tester.tap(find.bySemanticsLabel('Steam'));
    expect(session.sent.whereType<Launch>().single.id, 'a1');
  });

  testWidgets('with names shown, a pinned tile has its label', (tester) async {
    session.store.showAppLabels.value = true;
    await tester.pumpWidget(host(PinnedPage(session: session, page: page, onChanged: (_) {})));
    expect(find.text('Steam'), findsOneWidget);
    session.store.showAppLabels.value = false;
    await tester.pump();
    expect(find.text('Steam'), findsNothing);
  });

  testWidgets('taskbar tiles always show their titles', (tester) async {
    session.windows.value = [win(1, 'Chrome')];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    expect(find.text('Chrome'), findsOneWidget);
  });

  testWidgets('the Pages editor has the switch, and flipping it saves', (tester) async {
    var saved = 0;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => editPages(context, Layout.initial(), appLabels: session.store.showAppLabels, onSettingChanged: () => saved++),
          child: const Text('go'),
        ),
      ),
    ));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show app names on pinned tiles'));
    await tester.pump();
    expect(session.store.showAppLabels.value, isTrue);
    expect(saved, 1);
  });
}
