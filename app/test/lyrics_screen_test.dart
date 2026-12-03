import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/main.dart';
import 'package:pocketdeck/pages/cdj_button.dart';
import 'package:pocketdeck/pages/clock_page.dart';
import 'package:pocketdeck/pages/lyrics_screen.dart';
import 'package:pocketdeck/pages/media_page.dart';
import 'package:pocketdeck/pages/turntable.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';
import 'media_fakes.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  Future<String?> words(Uri url) async =>
      jsonEncode({'duration': 480, 'syncedLyrics': '[00:01.00]${url.queryParameters['track_name']} line one\n[00:40.00]${url.queryParameters['track_name']} line two'});

  Future<void> open(WidgetTester tester, {Size size = const Size(832, 384)}) async {
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(Padding(padding: const EdgeInsets.only(top: 56), child: MediaPage(session: session, fetch: words))));
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
  }

  for (final size in [const Size(832, 384), const Size(740, 360), const Size(1280, 800)]) {
    testWidgets('the lyrics and full screen buttons sit after the next button on $size', (tester) async {
      session.media.value = media(state: 'paused');
      await open(tester, size: size);
      final next = tester.getRect(find.bySemanticsLabel('Next'));
      final lyrics = tester.getRect(find.byTooltip('Show lyrics'));
      final full = tester.getRect(find.byTooltip('Full screen lyrics'));
      expect(lyrics.left, greaterThanOrEqualTo(next.right));
      expect(lyrics.center.dy, closeTo(next.center.dy, 1));
      expect(full.left, greaterThanOrEqualTo(lyrics.right));
      expect(full.center.dy, closeTo(next.center.dy, 1));
      expect(full.right, lessThanOrEqualTo(size.width));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('full screen shows only the words, with the song named small in a corner', (tester) async {
    session.media.value = media(state: 'paused', position: 42);
    await open(tester);
    await tester.tap(find.byTooltip('Full screen lyrics'));
    await tester.pumpAndSettle();
    expect(find.text('Weightless line two'), findsOneWidget);
    expect(find.text('Weightless'), findsOneWidget);
    expect(find.text('Marconi Union'), findsOneWidget);
    for (final type in [Turntable, CdjButton, Slider, IconButton]) {
      expect(find.byType(type), findsNothing, reason: '$type');
    }
    final title = tester.getRect(find.text('Weightless'));
    expect(title.left, lessThan(80));
    expect(title.top, lessThan(48));
    expect(tester.widget<Text>(find.text('Weightless')).style!.fontSize, lessThanOrEqualTo(16));
    expect(tester.widget<Text>(find.text('Weightless line two')).style!.fontSize, greaterThanOrEqualTo(48));
    expect(title.bottom, lessThan(tester.getRect(find.text('Weightless line two')).top));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('it follows the next song, and a tap beside the words leaves it', (tester) async {
    session.media.value = media(state: 'paused', position: 42);
    await open(tester);
    await tester.tap(find.byTooltip('Full screen lyrics'));
    await tester.pumpAndSettle();
    session.media.value = media(state: 'paused', title: 'Next one', position: 42);
    await settle(tester);
    expect(find.text('Next one line two'), findsOneWidget);
    expect(find.text('Next one'), findsOneWidget);
    await tester.tapAt(Offset(24, tester.getCenter(find.text('Next one line two')).dy)); // level with the line, beside it
    await tester.pumpAndSettle();
    expect(find.byType(LyricsScreen), findsNothing);
    expect(session.sent, isEmpty);
    expect(session.store.showLyrics.value, isFalse); // the page is as you left it
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('full screen, a tap on a line plays from there and stays', (tester) async {
    session.media.value = media(state: 'paused', position: 42);
    await open(tester);
    await tester.tap(find.byTooltip('Full screen lyrics'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Weightless line two'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byType(LyricsScreen), findsOneWidget);
    expect(session.sent.whereType<MediaSeek>().single.position, 40);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the screen stays on the lyrics while the song plays, and may idle once paused', (tester) async {
    useLandscapePhone(tester);
    session
      ..state.value = LinkState.connected
      ..media.value = media();
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byTooltip('Full screen lyrics'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(minutes: 5));
    expect(find.byType(ClockPage), findsNothing);
    session.media.value = media(state: 'paused');
    await tester.pump(const Duration(minutes: 3));
    expect(find.byType(ClockPage), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
