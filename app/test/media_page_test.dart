import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/cdj_button.dart';
import 'package:pocketdeck/pages/media_page.dart';
import 'package:pocketdeck/pages/turntable.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';
import 'media_fakes.dart';

void main() {
  late FakeSession session;
  late List<String> buzzes;
  setUp(() => session = FakeSession());

  final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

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
    await tester.pumpWidget(host(Padding(padding: const EdgeInsets.only(top: 56), child: MediaPage(session: session))));
  }

  TurntableState deck(WidgetTester tester) => tester.state<TurntableState>(find.byType(Turntable));

  Slider seekBar(WidgetTester tester) => tester.widget<Slider>(find.byKey(const ValueKey('seek')));
  CdjButtonState button(WidgetTester tester, String label) => tester.state<CdjButtonState>(find.byWidgetPredicate((w) => w is CdjButton && w.label == label));

  Future<void> seconds(WidgetTester tester, double n) async {
    for (var i = 0; i < n * 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the heart shows whether the track is liked, and flips it', (tester) async {
    session.media.value = media(liked: false);
    await open(tester);
    await tester.tap(find.byTooltip('Like'));
    expect(session.sent.whereType<MediaLike>().single.liked, isTrue);
    session.media.value = media(liked: true);
    await tester.pump();
    await tester.tap(find.byTooltip('Remove from liked'));
    expect(session.sent.whereType<MediaLike>().last.liked, isFalse);
  });

  testWidgets('no heart where the player cannot tell', (tester) async {
    session.media.value = media();
    await open(tester);
    expect(find.byTooltip('Like'), findsNothing);
    expect(find.byTooltip('Remove from liked'), findsNothing);
  });

  testWidgets('says so when nothing is playing', (tester) async {
    await open(tester);
    expect(find.text('Nothing is playing'), findsOneWidget);
    session.media.value = nothing;
    await tester.pump();
    expect(find.text('Nothing is playing'), findsOneWidget);
  });

  for (final size in [phoneLandscape, const Size(832, 384), const Size(1280, 800), const Size(740, 360)]) {
    testWidgets('the card holds the track; progress, buttons and volume sit beside it on $size', (tester) async {
      session.volume.value = const VolumeState(level: 1, muted: false);
      session.media.value = media(state: 'paused', title: 'A very long title that goes on and on ' * 8, position: 3600, duration: 36000);
      await open(tester, size: size);
      final card = tester.getRect(find.byKey(const ValueKey('turntable')));
      expect(card.width, closeTo(card.height, 0.5));
      for (final text in [find.textContaining('A very long title'), find.text('Marconi Union'), find.text('Spotify')]) {
        expect(find.descendant(of: find.byType(Turntable), matching: text), findsOneWidget);
      }
      for (final f in [find.text('1:00:00'), find.text('-9:00:00'), find.text('100%'), find.bySemanticsLabel('Play'), find.bySemanticsLabel('Next')]) {
        expect(tester.getRect(f).left, greaterThan(card.right));
        expect(tester.getRect(f).right, lessThanOrEqualTo(size.width));
        expect(tester.getRect(f).bottom, lessThanOrEqualTo(size.height));
      }
      // the track again, large, over the progress bar
      final bar = tester.getRect(find.byKey(const ValueKey('seek')));
      for (final text in [find.textContaining('A very long title'), find.text('Marconi Union')]) {
        final beside = find.byElementPredicate((e) => text.evaluate().contains(e) && tester.getRect(find.byElementPredicate((x) => x == e)).left > card.right);
        expect(beside, findsOneWidget);
        expect(tester.getRect(beside).bottom, lessThanOrEqualTo(bar.top));
      }
      // play is the big one, and none of them is oversized
      final play = tester.getSize(find.bySemanticsLabel('Play')).width;
      expect(play, greaterThan(tester.getSize(find.bySemanticsLabel('Next')).width));
      expect(play, lessThanOrEqualTo(76));
      expect(find.byType(Scrollable), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('the deck button glows while playing and blinks while paused', (tester) async {
    session.media.value = media();
    await open(tester);
    expect(button(tester, 'Pause').glowing, isTrue);
    await seconds(tester, 1);
    expect(button(tester, 'Pause').glowing, isTrue);
    session.media.value = media(state: 'paused');
    await tester.pump();
    final seen = <bool>{};
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      seen.add(button(tester, 'Play').glowing);
    }
    expect(seen, {true, false});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the record spins while playing and coasts to a stop on pause', (tester) async {
    session.media.value = media();
    await open(tester);
    await seconds(tester, 2);
    final spun = deck(tester).angle;
    expect(spun, greaterThan(1));
    session.media.value = media(state: 'paused');
    await seconds(tester, 3);
    final stopped = deck(tester).angle;
    expect(stopped, greaterThan(spun)); // it coasted
    await seconds(tester, 1);
    expect(deck(tester).angle, stopped);
  });

  testWidgets('the rim of strobe dots turns with the record, and rests when it does', (tester) async {
    session.media.value = media();
    await open(tester);
    await seconds(tester, 2);
    final strobe = find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_Strobe');
    expect(strobe, findsOneWidget);
    final turning = find.ancestor(of: strobe, matching: find.byType(Transform)).first;
    final before = tester.widget<Transform>(turning).transform.storage.toList();
    await seconds(tester, 1);
    expect(tester.widget<Transform>(turning).transform.storage.toList(), isNot(before));
    session.media.value = media(state: 'paused');
    await seconds(tester, 4);
    final still = tester.widget<Transform>(turning).transform.storage.toList();
    await seconds(tester, 1);
    expect(tester.widget<Transform>(turning).transform.storage.toList(), still);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the arm swings onto the record while playing and parks when paused', (tester) async {
    session.media.value = media(state: 'paused', position: 0, duration: 100);
    await open(tester);
    expect(deck(tester).arm, 0);
    session.media.value = media(position: 0, duration: 100);
    await seconds(tester, 1.5);
    expect(deck(tester).arm, closeTo(Turntable.armStart, 1));
    session.media.value = media(state: 'paused', position: 100, duration: 100);
    await seconds(tester, 1.5);
    expect(deck(tester).arm, 0);
  });

  testWidgets('reduced motion: nothing spins, the arm is simply in place', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    session.media.value = media();
    await open(tester);
    await tester.pumpAndSettle();
    expect(deck(tester).angle, 0);
    expect(deck(tester).arm, greaterThanOrEqualTo(Turntable.armStart));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('shows the artwork on the record', (tester) async {
    session.iconBytes['art:x'] = png;
    session.media.value = media(state: 'paused', art: 'art:x');
    await open(tester);
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(2)); // the record and its small copy
    session.media.value = media(state: 'paused', art: null);
    await tester.pump();
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('the last cover stays until the next one arrives, and a late one is asked for again', (tester) async {
    session.iconBytes['art:x'] = png;
    session.media.value = media(state: 'paused', art: 'art:x');
    await open(tester);
    await tester.pump();
    session.media.value = media(state: 'paused', title: 'Next', art: 'art:y');
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(2)); // still the old one
    expect(deck(tester).artShown, 'art:x');
    session.iconBytes['art:y'] = png; // the laptop has it now
    await seconds(tester, 2);
    expect(deck(tester).artShown, 'art:y');
  });

  testWidgets('the buttons and the record send media keys, with a buzz', (tester) async {
    session.media.value = media(state: 'paused');
    await open(tester);
    for (final label in ['Previous', 'Play', 'Next']) {
      await tester.tap(find.bySemanticsLabel(label));
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tapAt(tester.getCenter(find.bySemanticsLabel(RegExp('Record'))));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.sent.whereType<Media>().map((m) => m.op), ['prev', 'playpause', 'next', 'playpause']);
    expect(buzzes, hasLength(4));
    session.media.value = media();
    await tester.pump();
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    expect(find.bySemanticsLabel('Play'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dragging the progress bar seeks once, on release, and holds there', (tester) async {
    session.media.value = media(state: 'paused', position: 0, duration: 100);
    await open(tester);
    final bar = tester.getRect(find.byKey(const ValueKey('seek')));
    final drag = await tester.startGesture(bar.centerLeft + const Offset(16, 0));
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
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a seek the app ignores lets go after a few seconds', (tester) async {
    session.media.value = media(state: 'paused', position: 0, duration: 100);
    await open(tester);
    await tester.tapAt(tester.getCenter(find.byKey(const ValueKey('seek'))));
    await tester.pump();
    expect(seekBar(tester).value, greaterThan(40));
    await seconds(tester, 4);
    expect(seekBar(tester).value, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('no seeking when the app cannot, or the length is unknown', (tester) async {
    session.media.value = media(state: 'paused', canSeek: false);
    await open(tester);
    expect(seekBar(tester).onChanged, isNull);
    session.media.value = media(state: 'paused', duration: 0, canSeek: false, position: 5);
    await tester.pump();
    expect(seekBar(tester).onChanged, isNull);
    expect(find.text('--:--'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the volume stands upright down the right side; up is louder', (tester) async {
    session.volume.value = const VolumeState(level: 0.5, muted: false);
    session.media.value = media(state: 'paused');
    await open(tester);
    final slider = tester.getRect(find.byType(Slider).last);
    expect(slider.height, greaterThan(slider.width * 2));
    expect(slider.left, greaterThan(tester.getRect(find.byKey(const ValueKey('seek'))).right));
    expect(slider.right, greaterThan(phoneLandscape.width - 96));
    await tester.drag(find.byType(Slider).last, const Offset(0, -80));
    await tester.pump(const Duration(milliseconds: 200));
    expect(session.sent.whereType<VolumeCmd>().last.level, greaterThan(0.6));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the volume slider works the laptop volume, and mute buzzes', (tester) async {
    session.volume.value = const VolumeState(level: 0.5, muted: false);
    session.media.value = media(state: 'paused');
    await open(tester);
    await tester.tap(find.byTooltip('Mute'));
    expect((session.sent.single as VolumeCmd).op, 'mute');
    expect(buzzes, hasLength(1));
  });
}
