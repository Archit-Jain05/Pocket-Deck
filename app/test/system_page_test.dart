import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/look/look.dart';
import 'package:pocketdeck/pages/system_page.dart';
import 'package:pocketdeck/pages/tile.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession()..volume.value = const VolumeState(level: 0.5, muted: false));

  SystemState state({bool? wifi = true, String? network = 'Home 5G', bool? bluetooth = true, int? brightness = 60, bool? micMuted = false, int? powerMode = 1, bool? batterySaver = false}) =>
      SystemState(wifi: wifi, network: network, bluetooth: bluetooth, brightness: brightness, micMuted: micMuted, powerMode: powerMode, batterySaver: batterySaver);

  Future<void> show(WidgetTester tester, [SystemState? s]) async {
    useLandscapePhone(tester);
    session.controls.value = s ?? state();
    await tester.pumpWidget(host(SystemPage(session: session)));
    session.sent.clear();
  }

  List<bool> subs() => [for (final m in session.sent.whereType<SystemSub>()) m.on];
  List<(String, int)> cmds() => [for (final m in session.sent.whereType<SystemCmd>()) (m.op, m.value)];

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('every icon on the page is white, even when a control is unavailable', (tester) async {
    await show(tester, state(wifi: null, bluetooth: null, brightness: null, micMuted: null, powerMode: null, batterySaver: null)); // nothing available
    final unavailable = [for (final i in tester.widgetList<Icon>(find.descendant(of: find.byType(SystemPage), matching: find.byType(Icon)))) i.color];
    expect(unavailable, isNotEmpty);
    expect(unavailable.toSet(), {C.text});
    await show(tester); // and with everything available
    final available = [for (final i in tester.widgetList<Icon>(find.descendant(of: find.byType(SystemPage), matching: find.byType(Icon)))) i.color];
    expect(available.toSet(), {C.text});
  });

  testWidgets('subscribes while shown, and again after a reconnect', (tester) async {
    await tester.pumpWidget(host(SystemPage(session: session)));
    expect(subs(), [true]);
    expect(find.text('Waiting for the laptop…'), findsOneWidget);
    session.state.value = LinkState.reconnecting;
    session.state.value = LinkState.connected;
    expect(subs(), [true, true]);
    await tester.pumpWidget(host(const SizedBox()));
    expect(subs(), [true, true, false]);
  });

  testWidgets('stops while the app is out of sight', (tester) async {
    await tester.pumpWidget(host(SystemPage(session: session)));
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    session.state.value = LinkState.connected; // reconnecting in the background asks for nothing
    expect(subs(), [true, false]);
    for (final s in [AppLifecycleState.inactive, AppLifecycleState.resumed]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    expect(subs(), [true, false, true]);
  });

  testWidgets('swiping between two system pages stays subscribed; leaving them stops', (tester) async {
    final layout = Layout([
      DeckPage(id: 'a', kind: PageKind.system, title: 'One'),
      DeckPage(id: 'b', kind: PageKind.system, title: 'Two'),
      DeckPage(id: 'w', kind: PageKind.windows, title: 'Taskbar'),
    ]);
    await tester.pumpWidget(host(DeckView(session: session, layout: layout)));
    await swipeDeck(tester, -600);
    await tester.pumpAndSettle();
    expect(subs().last, isTrue);
    await swipeDeck(tester, -600);
    await tester.pumpAndSettle();
    expect(subs().last, isFalse);
  });

  testWidgets('shows what the laptop says, on one screen without scrolling', (tester) async {
    await show(tester);
    for (final text in ['Wi-Fi\nHome 5G', 'Bluetooth\nOn', 'Mic\nOn', 'Power\nBalanced', 'Battery saver\nOff', 'Sound\nOn', '60%', '50%']) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.descendant(of: find.byType(SystemPage), matching: find.byType(Scrollable)), findsNothing);
    for (final e in find.byType(DeckTile).evaluate()) {
      final r = tester.getRect(find.byWidget(e.widget));
      expect(r.bottom, lessThanOrEqualTo(phoneLandscape.height));
      expect(r.right, lessThanOrEqualTo(phoneLandscape.width));
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('what the laptop cannot offer says so and does nothing', (tester) async {
    session.volume.value = null;
    await show(tester, state(wifi: null, network: null, bluetooth: null, brightness: null, micMuted: null, powerMode: null, batterySaver: null));
    for (final name in ['Wi-Fi', 'Bluetooth', 'Mic', 'Power', 'Battery saver', 'Sound']) {
      await tap(tester, '$name\nUnavailable');
    }
    expect(find.text('Unavailable'), findsNWidgets(2)); // the two sliders
    expect(tester.widgetList<Slider>(find.byType(Slider)).map((s) => s.onChanged), [null, null]);
    expect(session.sent, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mic, sound and turning a radio on send at once', (tester) async {
    await show(tester, state(wifi: false, network: null, bluetooth: false));
    await tap(tester, 'Wi-Fi\nOff');
    await tap(tester, 'Bluetooth\nOff');
    await tap(tester, 'Mic\nOn');
    await tap(tester, 'Sound\nOn');
    expect(cmds(), [('wifi', 1), ('bluetooth', 1), ('mic_mute', 1)]);
    expect(session.sent.whereType<VolumeCmd>().single.op, 'mute');
  });

  for (final (tile, op) in [('Bluetooth\nOn', 'bluetooth'), ('Wi-Fi\nHome 5G', 'wifi')]) {
    testWidgets('turning $op off asks first', (tester) async {
      await show(tester);
      await tap(tester, tile);
      expect(find.textContaining('lose the laptop'), findsOneWidget);
      await tap(tester, 'Cancel');
      expect(cmds(), isEmpty);
      await tap(tester, tile);
      await tap(tester, 'Turn off');
      expect(cmds(), [(op, 0)]);
    });
  }

  testWidgets('power mode is chosen from the three', (tester) async {
    await show(tester);
    await tap(tester, 'Power\nBalanced');
    await tap(tester, 'Best performance');
    expect(cmds(), [('power_mode', 2)]);
  });

  testWidgets('sliders send whole brightness percent and a 0..1 volume, and follow the laptop', (tester) async {
    await show(tester);
    await tester.drag(find.byType(Slider).first, const Offset(600, 0));
    await tester.pump(const Duration(seconds: 1));
    expect(cmds().last, ('brightness', 100));
    await tester.drag(find.byType(Slider).last, const Offset(-600, 0));
    await tester.pump(const Duration(seconds: 1));
    final volume = session.sent.whereType<VolumeCmd>().last;
    expect((volume.op, volume.level), ('set', 0.0));
    session.controls.value = state(brightness: 30);
    await tester.pump();
    expect(find.text('30%'), findsOneWidget);
  });

  testWidgets('pressing a tile buzzes', (tester) async {
    var buzzes = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), (_) async {
      buzzes++;
      return null;
    });
    await show(tester);
    await tap(tester, 'Mic\nOn');
    await tap(tester, 'Bluetooth\nOn');
    await tap(tester, 'Turn off');
    expect(buzzes, 3);
  });

  testWidgets('the page can be added from Edit pages and is kept', (tester) async {
    await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
    await tester.tap(find.byKey(const ValueKey('page-title'))); // the page settings are in the page dial
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit pages'));
    await tester.pumpAndSettle();
    await tap(tester, 'Add page');
    await tap(tester, 'System controls');
    await tap(tester, 'Done');
    final saved = Layout.fromJson(session.store.layout!.toJson());
    expect(saved.pages[saved.pages.length - 2].kind, PageKind.system);
  });
}
