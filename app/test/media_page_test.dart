import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/media_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';
import 'media_fakes.dart';

void main() {
  late FakeSession session;
  late List<String> buzzes;
  setUp(() => session = FakeSession());

  Future<void> open(WidgetTester tester, {Size size = phoneLandscape}) async {
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    buzzes = [];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), (call) async {
      buzzes.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), null));
    // The page gets what's left under the deck's title bar.
    await tester.pumpWidget(host(Padding(padding: const EdgeInsets.only(top: 48), child: MediaPage(session: session))));
  }

  Slider seekBar(WidgetTester tester) => tester.widget<Slider>(find.byKey(const ValueKey('seek')));

  testWidgets('says so when nothing is playing', (tester) async {
    await open(tester);
    expect(find.text('Nothing is playing'), findsOneWidget);
    session.media.value = nothing;
    await tester.pump();
    expect(find.text('Nothing is playing'), findsOneWidget);
  });

  for (final size in [phoneLandscape, const Size(1280, 800), const Size(740, 360)]) {
    testWidgets('shows the track on $size without scrolling or overflowing', (tester) async {
      session.volume.value = const VolumeState(level: 1, muted: false);
      session.media.value = media(title: 'A very long title that goes on and on ' * 8, position: 3600, duration: 36000);
      await open(tester, size: size);
      expect(find.textContaining('A very long title'), findsOneWidget);
      expect(find.text('Marconi Union'), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);
      expect(find.text('1:00:00'), findsOneWidget);
      expect(find.text('10:00:00'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget);
      expect(find.byType(Scrollable), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('shows the artwork the laptop sends', (tester) async {
    session.iconBytes['art:x'] = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    session.media.value = media(art: 'art:x');
    await open(tester);
    await tester.pump();
    expect(find.byType(Image), findsOneWidget);
    session.media.value = media(art: null);
    await tester.pump();
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('the buttons send media keys, with a buzz', (tester) async {
    session.media.value = media();
    await open(tester);
    for (final label in ['Previous', 'Pause', 'Next']) {
      await tester.tap(find.bySemanticsLabel(label));
    }
    expect(session.sent.whereType<Media>().map((m) => m.op), ['prev', 'playpause', 'next']);
    expect(buzzes, hasLength(3));
    session.media.value = media(state: 'paused');
    await tester.pump();
    expect(find.bySemanticsLabel('Play'), findsOneWidget);
    expect(find.bySemanticsLabel('Pause'), findsNothing);
  });

  testWidgets('dragging the progress bar seeks once, on release, and holds there', (tester) async {
    session.media.value = media(state: 'paused', position: 0, duration: 100);
    await open(tester);
    final bar = tester.getRect(find.byKey(const ValueKey('seek')));
    final drag = await tester.startGesture(bar.centerLeft + const Offset(32, 0));
    await drag.moveTo(bar.center);
    await tester.pump();
    expect(session.sent, isEmpty);
    await drag.up();
    await tester.pump();
    final seek = session.sent.single as MediaSeek;
    expect(seek.position, closeTo(50, 3));
    expect(seekBar(tester).value, seek.position);
    expect(buzzes, hasLength(1));
    // The laptop's next word wins.
    session.media.value = media(state: 'paused', position: 60, duration: 100);
    await tester.pump();
    expect(seekBar(tester).value, 60);
  });

  testWidgets('a seek the app ignores lets go after a few seconds', (tester) async {
    session.media.value = media(state: 'paused', position: 0, duration: 100);
    await open(tester);
    await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('seek'))));
    await tester.pump();
    expect(seekBar(tester).value, greaterThan(40));
    await tester.pump(const Duration(seconds: 4));
    expect(seekBar(tester).value, 0);
  });

  testWidgets('no seeking when the app cannot, or the length is unknown', (tester) async {
    session.media.value = media(canSeek: false);
    await open(tester);
    expect(seekBar(tester).onChanged, isNull);
    session.media.value = media(duration: 0, canSeek: false, position: 5);
    await tester.pump();
    expect(seekBar(tester).onChanged, isNull);
    expect(find.text('--:--'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the volume slider works the laptop volume, and mute buzzes', (tester) async {
    session.volume.value = const VolumeState(level: 0.5, muted: false);
    session.media.value = media();
    await open(tester);
    await tester.tap(find.byTooltip('Mute'));
    expect((session.sent.single as VolumeCmd).op, 'mute');
    expect(buzzes, hasLength(1));
  });
}
