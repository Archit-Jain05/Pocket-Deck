import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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

  /// A point on the card, given in the widget's own units.
  Offset on(WidgetTester tester, Offset units) {
    final card = tester.getRect(find.byKey(const ValueKey('card')));
    return card.topLeft + units * (card.width / Turntable.side);
  }

  /// A point on the progress ring, [turn] of the way round from the top.
  Offset ring(WidgetTester tester, double turn) {
    final a = turn * 2 * math.pi;
    return on(tester, Turntable.centre + Offset(math.sin(a), -math.cos(a)) * Turntable.ring);
  }

  Future<void> seconds(WidgetTester tester, double n) async {
    for (var i = 0; i < n * 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('says so when nothing is playing', (tester) async {
    await open(tester);
    expect(find.text('Nothing is playing'), findsOneWidget);
    session.media.value = nothing;
    await tester.pump();
    expect(find.text('Nothing is playing'), findsOneWidget);
  });

  for (final size in [phoneLandscape, const Size(832, 384), const Size(1280, 800), const Size(740, 360)]) {
    testWidgets('a square turntable card with the track fits $size', (tester) async {
      session.volume.value = const VolumeState(level: 1, muted: false);
      session.media.value = media(title: 'A very long title that goes on and on ' * 8);
      await open(tester, size: size);
      final card = tester.getRect(find.byKey(const ValueKey('card')));
      expect(card.width, closeTo(card.height, 0.5));
      expect(card.center.dx, closeTo(size.width / 2, 1));
      expect(card.height, closeTo(math.min(size.height - 56 - 24, (size.width - 32) * 0.6), 1));
      expect(find.textContaining('A very long title'), findsOneWidget);
      expect(find.text('Marconi Union'), findsOneWidget);
      expect(find.text('Spotify'), findsOneWidget);
      expect(tester.getRect(find.text('100%')).left, greaterThan(card.right));
      expect(find.byType(Scrollable), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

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

  testWidgets('shows the artwork on the record and its small copy', (tester) async {
    session.iconBytes['art:x'] = png;
    session.media.value = media(state: 'paused', art: 'art:x');
    await open(tester);
    await tester.pump();
    expect(find.byType(Image), findsNWidgets(2));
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
    await tester.tapAt(on(tester, Turntable.centre));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.sent.whereType<Media>().map((m) => m.op), ['prev', 'playpause', 'next', 'playpause']);
    expect(buzzes, hasLength(4));
    session.media.value = media();
    await tester.pump();
    expect(find.bySemanticsLabel('Pause'), findsOneWidget);
    expect(find.bySemanticsLabel('Play'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('dragging round the ring seeks once, on release, and holds there', (tester) async {
    session.media.value = media(state: 'paused', position: 0, duration: 100);
    await open(tester);
    final drag = await tester.startGesture(ring(tester, 0.25));
    await drag.moveTo(ring(tester, 0.4));
    await drag.moveTo(ring(tester, 0.5));
    await tester.pump();
    expect(session.sent, isEmpty);
    expect(find.text('0:50 / 1:40'), findsOneWidget); // where you'd land
    await drag.up();
    await tester.pump();
    final seek = session.sent.single as MediaSeek;
    expect(seek.position, closeTo(50, 2));
    expect(deck(tester).progress, closeTo(0.5, 0.02));
    expect(find.textContaining('/ 1:40'), findsNothing);
    // The laptop's next word wins.
    session.media.value = media(state: 'paused', position: 60, duration: 100);
    await tester.pump();
    expect(deck(tester).progress, closeTo(0.6, 0.001));
  });

  testWidgets('dragging past the top stops at the end instead of jumping across', (tester) async {
    session.media.value = media(state: 'paused', position: 0, duration: 100);
    await open(tester);
    final drag = await tester.startGesture(ring(tester, 0.9));
    await drag.moveTo(ring(tester, 0.97));
    await drag.moveTo(ring(tester, 0.08));
    await drag.up();
    expect((session.sent.single as MediaSeek).position, 100);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('a seek the app ignores lets go after a few seconds', (tester) async {
    session.media.value = media(state: 'paused', position: 0, duration: 100);
    await open(tester);
    await tester.tapAt(ring(tester, 0.5));
    await tester.pump();
    expect(deck(tester).progress, greaterThan(0.4));
    await seconds(tester, 4);
    expect(deck(tester).progress, 0);
  });

  testWidgets('no seeking when the app cannot, or the length is unknown', (tester) async {
    session.media.value = media(state: 'paused', canSeek: false);
    await open(tester);
    await tester.tapAt(ring(tester, 0.5));
    await tester.pump(const Duration(milliseconds: 100));
    session.media.value = media(state: 'paused', duration: 0, canSeek: false, position: 5);
    await tester.pump();
    await tester.tapAt(ring(tester, 0.5));
    await tester.pump(const Duration(milliseconds: 100));
    expect(session.sent, isEmpty);
    expect(deck(tester).progress, 0);
    expect(tester.takeException(), isNull);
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
