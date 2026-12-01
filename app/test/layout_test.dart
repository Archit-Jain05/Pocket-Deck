import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/session.dart';

void main() {
  Layout everyKind() => Layout([
        DeckPage(id: 'p1', kind: PageKind.pinned, title: 'Apps', tiles: [const AppTile('a1', 'Steam'), const EmptyTile(), const AppTile('a2', 'Discord')]),
        DeckPage(id: 'p2', kind: PageKind.windows, title: 'Taskbar'),
        DeckPage(id: 'p3', kind: PageKind.stats, title: 'Game stats'),
        DeckPage(id: 'p4', kind: PageKind.custom, title: 'Stream', tiles: [
          const MediaTile('playpause'),
          const VolumeTile('slider'),
          const KeysTile('ctrl+shift+m', 'Mute mic'),
        ]),
      ]);

  test('layout round-trips through JSON for every tile kind', () {
    final json = jsonDecode(jsonEncode(everyKind().toJson())) as Map<String, Object?>;
    expect(Layout.fromJson(json).toJson(), everyKind().toJson());
  });

  test('initial layout has pinned, windows, stats, media', () {
    expect(Layout.initial().pages.map((p) => p.kind), [PageKind.pinned, PageKind.windows, PageKind.stats, PageKind.media]);
    expect(Layout.initial().statsIndex, 2);
  });

  test('a saved "Windows" page is now called "Taskbar"; a page renamed by the user keeps its name', () {
    final layout = Layout.fromJson({
      'pages': [
        {'id': 'w', 'kind': 'windows', 'title': 'Windows', 'tiles': []},
        {'id': 'x', 'kind': 'windows', 'title': 'Work', 'tiles': []},
      ],
    });
    expect(layout.pages.map((p) => p.title), ['Taskbar', 'Work']);
    expect(Layout.initial().pages[1].title, 'Taskbar');
  });

  test('statsIndex is -1 without a stats page', () {
    expect(Layout([DeckPage(id: 'p', kind: PageKind.windows, title: 'W')]).statsIndex, -1);
  });

  test('an unknown tile kind in saved JSON is skipped, not a crash', () {
    final json = everyKind().toJson();
    ((json['pages'] as List)[3] as Map)['tiles'] = [
      {'kind': 'obs_scene', 'scene': 'Live'},
      {'kind': 'media', 'op': 'next'},
    ];
    ((json['pages'] as List)).add({'id': 'p9', 'kind': 'hologram', 'title': 'Future', 'tiles': []});
    final layout = Layout.fromJson(jsonDecode(jsonEncode(json)) as Map<String, Object?>);
    expect(layout.pages, hasLength(4));
    expect((layout.pages[3].tiles.single as MediaTile).op, 'next');
  });

  test('the store keeps the layout', () async {
    final dir = await Directory.systemTemp.createTemp('deck');
    final store = Store(File('${dir.path}/s.json'))..layout = everyKind();
    await store.save();
    final again = await Store.load(store.file);
    expect(again.layout!.toJson(), everyKind().toJson());
    await dir.delete(recursive: true);
  });

  test('a damaged layout is dropped but the pairing is kept', () async {
    final dir = await Directory.systemTemp.createTemp('deck');
    final f = File('${dir.path}/s.json')..writeAsStringSync('{"token":"t","device":"Phone","layout":{"pages":[{"id":7,"kind":"windows","title":"W"}]}}');
    final s = await Store.load(f);
    expect(s.token, 't');
    expect(s.layout, isNull);
    await dir.delete(recursive: true);
  });

  test('a saved layout with no pages counts as none', () async {
    final dir = await Directory.systemTemp.createTemp('deck');
    final f = File('${dir.path}/s.json')..writeAsStringSync('{"token":"t","layout":{"pages":[{"kind":"hologram"}]}}');
    expect((await Store.load(f)).layout, isNull);
    await dir.delete(recursive: true);
  });

  test('a store from before layouts loads with none', () async {
    final dir = await Directory.systemTemp.createTemp('deck');
    final f = File('${dir.path}/s.json')..writeAsStringSync('{"token":"t","device":"Phone"}');
    expect((await Store.load(f)).layout, isNull);
    await dir.delete(recursive: true);
  });

  test('the screen lock is off unless chosen, and kept', () async {
    final dir = await Directory.systemTemp.createTemp('deck');
    final store = Store(File('${dir.path}/s.json'));
    expect(store.stayBright.value, isFalse);
    store.stayBright.value = true;
    store.trackpadSpeed.value = 1.75;
    store.pagesOpen.value = true;
    store.showLyrics.value = true;
    await store.save();
    final loaded = await Store.load(store.file);
    expect(loaded.stayBright.value, isTrue);
    expect(loaded.trackpadSpeed.value, 1.75);
    expect(loaded.pagesOpen.value, isTrue);
    expect(loaded.showLyrics.value, isTrue);
    await dir.delete(recursive: true);
  });
}
