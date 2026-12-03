import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/media_page.dart';
import 'package:pocketdeck/pages/turntable.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';
import 'media_fakes.dart';

void main() {
  late FakeSession session;
  late List<Uri> asked;
  setUp(() {
    session = FakeSession();
    asked = [];
  });

  Future<String?> answer(Uri url) async {
    asked.add(url);
    final title = url.queryParameters['track_name'];
    if (url.path != '/api/get' || title == 'Silent') return null;
    return jsonEncode({'duration': 480, 'syncedLyrics': '[00:01.00]$title line one\n[00:40.00]$title line two\n[00:50.00]$title line three'});
  }

  Future<void> open(WidgetTester tester, {Future<String?> Function(Uri)? fetch, Size size = const Size(832, 384)}) async {
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(Padding(padding: const EdgeInsets.only(top: 56), child: MediaPage(session: session, fetch: fetch ?? answer))));
  }

  Future<void> tapLyrics(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Finder beside(String text) => find.descendant(of: find.byType(Turntable), matching: find.text(text)).evaluate().isEmpty
      ? find.text(text)
      : find.byElementPredicate((e) {
          if (!find.text(text).evaluate().contains(e)) return false;
          var inCard = false;
          e.visitAncestorElements((a) => !(inCard = a.widget is Turntable));
          return !inCard;
        });

  Color? colourOf(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style?.color;

  testWidgets('nothing is asked of the internet until lyrics are shown', (tester) async {
    session.media.value = media(state: 'paused');
    await open(tester);
    await tester.pump(const Duration(seconds: 2));
    expect(asked, isEmpty);
    expect(beside('Weightless'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the button swaps the title for the lyrics and back, and is remembered', (tester) async {
    session.media.value = media(state: 'paused', position: 42);
    await open(tester);
    await tapLyrics(tester, 'Show lyrics');
    expect(session.store.showLyrics.value, isTrue);
    expect(beside('Weightless'), findsNothing); // the card still names it
    expect(find.text('Weightless line two'), findsOneWidget);
    expect(find.byTooltip('Hide lyrics'), findsOneWidget);
    await tapLyrics(tester, 'Hide lyrics');
    expect(find.text('Weightless line two'), findsNothing);
    expect(beside('Weightless'), findsOneWidget);
    expect(session.store.showLyrics.value, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the line being sung stands out and moves with the song', (tester) async {
    session.store.showLyrics.value = true;
    session.media.value = media(state: 'paused', position: 42);
    await open(tester);
    await tester.pump(const Duration(milliseconds: 400));
    final now = colourOf(tester, 'Weightless line two');
    expect(now, isNot(colourOf(tester, 'Weightless line one')));
    expect(colourOf(tester, 'Weightless line one'), colourOf(tester, 'Weightless line three'));
    session.media.value = media(state: 'paused', position: 55);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(colourOf(tester, 'Weightless line three'), now);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tapping a line plays from there: it shows as sung at once, and stays while the laptop catches up', (tester) async {
    session.store.showLyrics.value = true;
    session.media.value = media(state: 'paused', position: 42);
    await open(tester, size: const Size(900, 900)); // the lines either side in full view
    await tester.pump(const Duration(milliseconds: 400));
    final sung = colourOf(tester, 'Weightless line two');
    await tester.tap(find.text('Weightless line one'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(session.sent.whereType<MediaSeek>().single.position, 1);
    expect(colourOf(tester, 'Weightless line one'), sung);
    await tester.pump(const Duration(seconds: 1)); // the old position doesn't pull it back
    expect(colourOf(tester, 'Weightless line one'), sung);
    session.media.value = media(state: 'paused', position: 1); // the laptop: it's there
    await tester.pump(const Duration(seconds: 4));
    expect(colourOf(tester, 'Weightless line one'), sung);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("a player that ignores the seek gets its own place back; one that can't seek isn't offered it", (tester) async {
    session.store.showLyrics.value = true;
    session.media.value = media(state: 'paused', position: 42);
    await open(tester, size: const Size(900, 900)); // the lines either side in full view
    await tester.pump(const Duration(milliseconds: 400));
    final sung = colourOf(tester, 'Weightless line two');
    await tester.tap(find.text('Weightless line one'));
    await tester.pump(const Duration(seconds: 4));
    expect(colourOf(tester, 'Weightless line two'), sung);
    session.sent.clear();
    session.media.value = media(state: 'paused', position: 42, canSeek: false);
    await tester.pump();
    await tester.tap(find.text('Weightless line one'), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.sent.whereType<MediaSeek>(), isEmpty);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new song brings its own lyrics, once; one without says so', (tester) async {
    session.store.showLyrics.value = true;
    session.media.value = media(state: 'paused');
    await open(tester);
    await tester.pump(const Duration(milliseconds: 400));
    session.media.value = media(state: 'paused', title: 'Silent');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('No lyrics for this song'), findsOneWidget);
    expect(find.textContaining('Weightless line'), findsNothing);
    session.media.value = media(state: 'paused', position: 42);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Weightless line two'), findsOneWidget);
    expect(asked.where((u) => u.path == '/api/get' && u.queryParameters['track_name'] == 'Weightless'), hasLength(1));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets("a slow answer for the last song doesn't show under the next", (tester) async {
    final slow = Completer<String?>();
    session.store.showLyrics.value = true;
    session.media.value = media(state: 'paused', title: 'Slow', position: 5);
    await open(tester, fetch: (url) => url.queryParameters['track_name'] == 'Slow' ? slow.future : answer(url));
    expect(find.text('Finding lyrics…'), findsOneWidget);
    session.media.value = media(state: 'paused', position: 42);
    await tester.pump();
    slow.complete(jsonEncode({'duration': 480, 'syncedLyrics': '[00:01.00]old words'}));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('old words'), findsNothing);
    expect(find.text('Weightless line two'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the line being sung is big and stays in the middle as the song goes on', (tester) async {
    session.store.showLyrics.value = true;
    session.media.value = media(state: 'paused', position: 42);
    await open(tester);
    await tester.pumpAndSettle();
    double middle() => tester.getCenter(find.byKey(const ValueKey('lyrics'))).dy;
    expect(tester.widget<Text>(find.text('Weightless line two')).style!.fontSize, greaterThanOrEqualTo(28));
    expect(tester.getCenter(find.text('Weightless line two')).dy, closeTo(middle(), 2));
    // the others are drawn smaller
    expect(tester.getRect(find.text('Weightless line one')).height, lessThan(tester.getRect(find.text('Weightless line two')).height));
    session.media.value = media(state: 'paused', position: 55);
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Weightless line three')).dy, closeTo(middle(), 2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the roll scrolls by hand to any line to play from there, and left alone comes back to the song', (tester) async {
    // a long song: a line every ten seconds
    Future<String?> long(Uri url) async => url.path != '/api/get'
        ? null
        : jsonEncode({'duration': 480, 'syncedLyrics': [for (var i = 0; i < 24; i++) '[${(i * 10 ~/ 60).toString().padLeft(2, '0')}:${(i * 10 % 60).toString().padLeft(2, '0')}.00]Verse $i'].join('\n')});
    session.store.showLyrics.value = true;
    session.media.value = media(state: 'paused', position: 12);
    await open(tester, fetch: long);
    await tester.pumpAndSettle();
    double middle() => tester.getCenter(find.byKey(const ValueKey('lyrics'))).dy;
    expect(tester.getCenter(find.text('Verse 1')).dy, closeTo(middle(), 2));
    expect(find.text('Verse 14').hitTestable(), findsNothing);

    await tester.drag(find.byKey(const ValueKey('lyrics')), const Offset(0, -700));
    await tester.pump(const Duration(milliseconds: 600));
    await tester.pump(const Duration(seconds: 1)); // the song goes on, but the roll stays where it was put
    expect(tester.getCenter(find.text('Verse 1')).dy, lessThan(middle() - 300));
    final far = find.text('Verse 14').hitTestable();
    expect(far, findsOneWidget);
    await tester.tap(far);
    await tester.pumpAndSettle();
    expect(session.sent.whereType<MediaSeek>().single.position, 140);
    expect(tester.getCenter(find.text('Verse 14')).dy, closeTo(middle(), 2));

    session.media.value = media(state: 'paused', position: 140);
    await tester.pump();
    await tester.drag(find.byKey(const ValueKey('lyrics')), const Offset(0, 500));
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getCenter(find.text('Verse 14')).dy, greaterThan(middle() + 200));
    await tester.pump(const Duration(seconds: 4)); // let go and left alone
    await tester.pumpAndSettle();
    expect(tester.getCenter(find.text('Verse 14')).dy, closeTo(middle(), 2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a dim copy of the cover sits behind the words, only while they show', (tester) async {
    session.iconBytes['art:x'] = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
    session.media.value = media(state: 'paused', art: 'art:x');
    await open(tester);
    await tester.pump();
    expect(find.byKey(const ValueKey('backdrop')), findsNothing);
    await tapLyrics(tester, 'Show lyrics');
    expect(find.descendant(of: find.byKey(const ValueKey('backdrop')), matching: find.byType(Image)), findsOneWidget);
    await tapLyrics(tester, 'Hide lyrics');
    expect(find.byKey(const ValueKey('backdrop')), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [const Size(832, 384), const Size(740, 360), const Size(1280, 800)]) {
    testWidgets('long lines fit above the progress bar on $size', (tester) async {
      session.store.showLyrics.value = true;
      session.media.value = media(state: 'paused', position: 42);
      final long = 'a very long line of words that keeps going ' * 4;
      await open(tester, size: size, fetch: (_) async => jsonEncode({'duration': 480, 'syncedLyrics': '[00:01.00]$long\n[00:40.00]$long!\n[00:50.00]$long?'}));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
      expect(tester.getRect(find.text('$long!')).bottom, lessThanOrEqualTo(tester.getRect(find.byKey(const ValueKey('seek'))).top));
      await tester.pumpWidget(const SizedBox());
    });
  }
}
