import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/edit/add_tile.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/custom_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  late DeckPage page;
  late List<DeckPage> changed;

  setUp(() {
    session = FakeSession();
    page = DeckPage(id: 'c', kind: PageKind.custom, title: 'Stream');
    changed = [];
  });

  Widget custom() => host(CustomPage(session: session, page: page, onChanged: changed.add));

  testWidgets('media tile sends its op', (tester) async {
    page.tiles = [const MediaTile('playpause'), const MediaTile('next')];
    await tester.pumpWidget(custom());
    await tester.tap(find.text('Next'));
    expect((session.sent.single as Media).op, 'next');
  });

  testWidgets('volume buttons send their op', (tester) async {
    page.tiles = [const VolumeTile('up'), const VolumeTile('mute')];
    await tester.pumpWidget(custom());
    await tester.tap(find.text('Volume up'));
    await tester.tap(find.text('Mute'));
    expect(session.sent.map((m) => (m as VolumeCmd).op), ['up', 'mute']);
  });

  testWidgets('volume slider sends set with the dragged level, at most every 100 ms', (tester) async {
    page.tiles = [const VolumeTile('slider')];
    session.volume.value = const VolumeState(level: 0.5, muted: false);
    await tester.pumpWidget(custom());
    final slider = find.byType(Slider);
    final gesture = await tester.startGesture(tester.getCenter(slider));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(8, 0));
      await tester.pump(const Duration(milliseconds: 10));
    }
    final duringDrag = session.sent.whereType<VolumeCmd>().length;
    expect(duringDrag, inInclusiveRange(1, 2)); // 100 ms of dragging
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 200));
    final sets = session.sent.whereType<VolumeCmd>().toList();
    expect(sets.every((m) => m.op == 'set'), isTrue);
    expect(sets.last.level, closeTo(tester.widget<Slider>(slider).value, 1e-9));
    expect(sets.last.level, greaterThan(0.5));
  });

  testWidgets('the slider follows volume_state from the laptop', (tester) async {
    page.tiles = [const VolumeTile('slider')];
    session.volume.value = const VolumeState(level: 0.2, muted: false);
    await tester.pumpWidget(custom());
    expect(tester.widget<Slider>(find.byType(Slider)).value, 0.2);
    session.volume.value = const VolumeState(level: 0.7, muted: false);
    await tester.pump();
    expect(tester.widget<Slider>(find.byType(Slider)).value, 0.7);
  });

  testWidgets('the volume slider spans two columns plus the gap', (tester) async {
    page.tiles = [const MediaTile('next'), const VolumeTile('slider')];
    await tester.pumpWidget(custom());
    final one = tester.getSize(find.byKey(const ValueKey('tile-0'))).width;
    final two = tester.getSize(find.byKey(const ValueKey('tile-1'))).width;
    expect(two, closeTo(one * 2 + 16, 0.5));
  });

  testWidgets('shortcut tile sends its combo', (tester) async {
    page.tiles = [const KeysTile('ctrl+shift+m', 'Mute mic')];
    await tester.pumpWidget(custom());
    await tester.tap(find.text('Mute mic'));
    expect((session.sent.single as Keys).combo, 'ctrl+shift+m');
  });

  testWidgets('long-press removes a tile and saves', (tester) async {
    page.tiles = [const MediaTile('next'), const MediaTile('stop')];
    await tester.pumpWidget(custom());
    await tester.longPress(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Next'), findsNothing);
    expect(changed.single.tiles.single, isA<MediaTile>());
  });

  testWidgets('long-press moves a tile later', (tester) async {
    page.tiles = [const MediaTile('next'), const MediaTile('stop')];
    await tester.pumpWidget(custom());
    await tester.longPress(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move later'));
    await tester.pumpAndSettle();
    expect(page.tiles.map((t) => (t as MediaTile).op), ['stop', 'next']);
  });

  testWidgets('adding a shortcut through the builder', (tester) async {
    await tester.pumpWidget(custom());
    await tester.tap(find.text('Add a button'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Add shortcut'), 200);
    await tester.tap(find.widgetWithText(FilterChip, 'Ctrl'));
    await tester.tap(find.widgetWithText(FilterChip, 'Shift'));
    await tester.pump();
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('D').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Mute mic');
    await tester.ensureVisible(find.text('Add shortcut'));
    await tester.tap(find.text('Add shortcut'));
    await tester.pumpAndSettle();
    final t = page.tiles.single as KeysTile;
    expect((t.combo, t.label), ('ctrl+shift+d', 'Mute mic'));
    expect(find.text('Mute mic'), findsOneWidget);
  });

  testWidgets('adding a media button', (tester) async {
    await tester.pumpWidget(custom());
    await tester.tap(find.text('Add a button'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Play / pause'));
    await tester.pumpAndSettle();
    expect((page.tiles.single as MediaTile).op, 'playpause');
  });

  test('the shortcut builder can only produce combos the laptop accepts', () {
    // The laptop's grammar (KeyCombo.cs): modifiers, then exactly one of these.
    final laptopKeys = {
      for (var c = 'a'.codeUnitAt(0); c <= 'z'.codeUnitAt(0); c++) String.fromCharCode(c),
      for (var d = 0; d <= 9; d++) '$d',
      for (var f = 1; f <= 24; f++) 'f$f',
      'enter', 'esc', 'tab', 'space', 'backspace', 'delete', 'insert', 'home', 'end', 'pgup', 'pgdn',
      'up', 'down', 'left', 'right', 'printscreen',
    };
    expect(shortcutKeys.toSet(), laptopKeys);
    final shape = RegExp(r'^((ctrl|shift|alt|win)\+)*[a-z0-9]+$');
    for (var mask = 0; mask < 16; mask++) {
      final mods = [for (var i = 0; i < 4; i++) if (mask & (1 << i) != 0) shortcutModifiers[i]];
      for (final k in shortcutKeys) {
        final combo = buildCombo(mods.reversed, k);
        expect(shape.hasMatch(combo), isTrue, reason: combo);
        expect(combo.split('+').toSet().length, combo.split('+').length, reason: 'no repeats: $combo');
        expect(combo.split('+').last, k);
      }
    }
    expect(buildCombo(['win', 'ctrl'], 'd'), 'ctrl+win+d'); // fixed modifier order
  });
}
