import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/cdj_button.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';
import 'media_fakes.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  Future<void> open(WidgetTester tester, [Layout? layout]) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(DeckView(session: session, layout: layout ?? Layout.initial())));
  }

  Future<void> play(WidgetTester tester, [String state = 'playing']) async {
    session.media.value = state == 'stopped' ? nothing : media(state: state);
    await tester.pumpAndSettle();
  }

  Future<void> game(WidgetTester tester, String state) async {
    session.game.value = Game(state: state, name: 'Doom', pid: 9);
    await tester.pumpAndSettle();
  }

  Future<void> wait(WidgetTester tester, int seconds) async {
    await tester.pump(Duration(seconds: seconds));
    await tester.pumpAndSettle();
  }

  Future<void> swipeBack(WidgetTester tester) async {
    await tester.fling(find.byType(PageView), const Offset(600, 0), 2000);
    await tester.pumpAndSettle();
  }

  /// The title bar's title.
  void on(String title) => expect(find.text(title), findsOneWidget);

  test('a layout saved before the media page gets one, once', () {
    final old = Layout([DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned')])
      ..addMediaPage()
      ..addMediaPage();
    expect(old.pages.map((p) => p.kind), [PageKind.pinned, PageKind.media]);
    expect(old.mediaIndex, 1);
    expect(Layout.fromJson(old.toJson()).mediaIndex, 1);
  });

  test('the media page is kept last, with its name', () {
    final layout = Layout([DeckPage(id: 'm', kind: PageKind.media, title: 'Music'), DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned')])..addMediaPage();
    expect(layout.pages.map((p) => p.title), ['Pinned', 'Music']);
  });

  testWidgets('a deck with an old layout shows the media page when something plays', (tester) async {
    await open(tester, Layout([DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned')]));
    await play(tester);
    on('Now playing');
  });

  testWidgets('playing switches to the media page, and stopping goes back', (tester) async {
    await open(tester);
    await play(tester);
    on('Now playing');
    await play(tester, 'stopped');
    on('Now playing'); // not yet: it may be the next track
    await wait(tester, 6);
    on('Pinned');
  });

  testWidgets('media already playing when the deck opens', (tester) async {
    session.media.value = media();
    await open(tester);
    await tester.pumpAndSettle();
    on('Now playing');
  });

  testWidgets('a short pause or a new track never bounces the page', (tester) async {
    await open(tester);
    await play(tester);
    await play(tester, 'paused');
    await wait(tester, 10);
    on('Now playing');
    await play(tester);
    await wait(tester, 60);
    on('Now playing');
  });

  testWidgets('a long pause goes back', (tester) async {
    await open(tester);
    await play(tester);
    await play(tester, 'paused');
    await wait(tester, 31);
    on('Pinned');
  });

  testWidgets('moving away is respected: no return, and no jump on the next track', (tester) async {
    await open(tester);
    await play(tester);
    await swipeBack(tester); // to Game stats
    await play(tester, 'stopped');
    await play(tester);
    on('Game stats');
    await play(tester, 'stopped');
    await wait(tester, 6);
    on('Game stats');
  });

  testWidgets('media starting during a game waits for the game to end', (tester) async {
    await open(tester);
    await game(tester, 'started');
    await play(tester);
    on('Game stats');
    await game(tester, 'ended');
    on('Now playing');
    await play(tester, 'stopped');
    await wait(tester, 6);
    on('Pinned');
  });

  testWidgets('a game takes over from media, and hands back', (tester) async {
    await open(tester);
    await play(tester);
    await game(tester, 'started');
    on('Game stats');
    await game(tester, 'ended');
    on('Now playing');
    await play(tester, 'stopped');
    await wait(tester, 6);
    on('Pinned');
  });

  testWidgets('media ending during a game does not move; the game goes back past it', (tester) async {
    await open(tester);
    await play(tester);
    await game(tester, 'started');
    await play(tester, 'stopped');
    await wait(tester, 6);
    on('Game stats');
    await game(tester, 'ended');
    on('Pinned');
  });

  testWidgets('moving during a game: neither switch moves you afterwards', (tester) async {
    await open(tester);
    await play(tester);
    await game(tester, 'started');
    await swipeBack(tester); // to Taskbar
    await game(tester, 'ended');
    on('Taskbar');
    await play(tester, 'stopped');
    await wait(tester, 6);
    on('Taskbar');
  });

  testWidgets('having left the media page, a game ending does not take you back to it', (tester) async {
    await open(tester);
    await play(tester);
    await swipeBack(tester); // to Game stats
    await swipeBack(tester); // to Taskbar
    await game(tester, 'started');
    await game(tester, 'ended');
    on('Taskbar');
  });

  testWidgets('media starting while on the stats page, then a game: back to media, then to stats', (tester) async {
    await open(tester);
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    await play(tester);
    await game(tester, 'started');
    on('Game stats');
    await game(tester, 'ended');
    on('Now playing');
    await play(tester, 'stopped');
    await wait(tester, 6);
    on('Game stats');
  });

  Future<void> swipeOn(WidgetTester tester) async {
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
  }

  testWidgets('with every player closed there is no media page', (tester) async {
    await open(tester);
    await swipeOn(tester);
    await swipeOn(tester);
    on('Game stats'); // the last page
    expect(find.text('Now playing'), findsNothing);
    await swipeOn(tester);
    on('Pinned'); // and round again: no media page in between
  });

  testWidgets('a paused player keeps the media page, to start the music from', (tester) async {
    await open(tester);
    await play(tester, 'paused');
    for (var i = 0; i < 3; i++) {
      await swipeOn(tester);
    }
    on('Now playing');
    await tester.tap(find.byWidgetPredicate((w) => w is CdjButton && w.label == 'Play'));
    await tester.pump(const Duration(seconds: 1));
    expect(session.sent.whereType<Media>().map((m) => m.op), ['playpause']);
  });

  testWidgets('closing the player takes the media page away, a moment later', (tester) async {
    await open(tester);
    await play(tester);
    on('Now playing');
    await play(tester, 'stopped'); // the player closed
    on('Now playing'); // not yet: it may only be between tracks
    await wait(tester, 6);
    on('Pinned'); // back where it came from
  });

  testWidgets('closing the player while you came back to it yourself lands on the page before', (tester) async {
    await open(tester);
    await play(tester);
    await swipeBack(tester);
    await swipeOn(tester); // back on Now playing by hand
    await play(tester, 'stopped');
    await wait(tester, 6);
    on('Game stats');
  });

  testWidgets('the media page cannot be removed or added again', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const ValueKey('page-title'))); // the page settings are in the page dial
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit pages'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Rename Now playing'), findsOneWidget);
    expect(find.byTooltip('Remove Now playing'), findsNothing);
  });
}
