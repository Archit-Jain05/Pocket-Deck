import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/pages/tile.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  testWidgets('shows the first page of the layout, titled', (tester) async {
    final session = FakeSession();
    await tester.pumpWidget(
      host(DeckView(session: session, layout: Layout.initial())),
    );
    expect(find.text('Pinned'), findsOneWidget);
    expect(find.byTooltip('Pin an app here'), findsNWidgets(10));
  });

  testWidgets(
    'on a pinned page, a long press starts editing, a tick finishes it, and there is no pencil',
    (tester) async {
      final session = FakeSession()
        ..apps.value = const [AppItem(id: 'a1', name: 'Steam', icon: 'i')];
      final layout = Layout.initial()
        ..pages.first.tiles = [const AppTile('a1', 'Steam')];
      await tester.pumpWidget(host(DeckView(session: session, layout: layout)));
      expect(find.byTooltip('Edit pinned apps'), findsNothing); // no pencil
      expect(find.byTooltip('Done editing'), findsNothing);
      expect(find.byTooltip('Remove Steam'), findsNothing);
      // a half second is no longer enough
      var g = await tester.startGesture(
        tester.getCenter(find.byType(DeckTile).first),
      );
      await tester.pump(const Duration(milliseconds: 600));
      await g.up();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Steam'), findsNothing);
      g = await tester.startGesture(
        tester.getCenter(find.byType(DeckTile).first),
      );
      await tester.pump(const Duration(milliseconds: 900));
      await g.up();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove Steam'), findsOneWidget);
      await tester.tap(find.byTooltip('Done editing'));
      await tester.pump();
      expect(find.byTooltip('Remove Steam'), findsNothing);
      expect(find.byTooltip('Done editing'), findsNothing);
    },
  );

  testWidgets('the page title is centred', (tester) async {
    await tester.pumpWidget(
      host(DeckView(session: FakeSession(), layout: Layout.initial())),
    );
    final screen = tester.getRect(find.byType(DeckView));
    expect(
      tester.getCenter(find.text('Pinned')).dx,
      closeTo(screen.center.dx, 1),
    );
  });

  testWidgets(
    'long press the title and slide: where the finger is along the screen picks the page',
    (tester) async {
      await tester.pumpWidget(
        host(DeckView(session: FakeSession(), layout: Layout.initial())),
      );
      expect(find.text('Pinned'), findsOneWidget);
      final screen = tester.getRect(find.byType(DeckView));
      final g = await tester.startGesture(
        tester.getCenter(find.byKey(const ValueKey('page-title'))),
      );
      await tester.pump(const Duration(milliseconds: 700));
      await g.moveTo(
        Offset(screen.right - 4, 20),
      ); // the far end: the last page
      await tester.pump();
      expect(find.byKey(const ValueKey('page-scrub')), findsOneWidget);
      await g.up();
      await tester.pumpAndSettle();
      expect(find.text('Pinned'), findsNothing); // not the first page any more
      expect(
        find.byKey(const ValueKey('page-dial')),
        findsNothing,
      ); // and no wheel opened
      expect(find.bySemanticsLabel('Close the page dial'), findsNothing);
    },
  );

  testWidgets('editing pages changes the deck and saves the layout', (
    tester,
  ) async {
    final session = FakeSession();
    await tester.pumpWidget(
      host(DeckView(session: session, layout: Layout.initial())),
    );
    await tester.tap(
      find.byKey(const ValueKey('page-title')),
    ); // the page settings are in the page dial
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit pages'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove Pinned'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Taskbar'), findsOneWidget); // now the first page
    // Store.save writing the file is covered in layout_test; here, the store got the new layout.
    expect(session.store.layout!.pages.map((p) => p.kind), [
      PageKind.windows,
      PageKind.stats,
      PageKind.media,
    ]);
  });

  group('stats and games', () {
    late FakeSession session;
    setUp(() => session = FakeSession()..state.value = LinkState.connected);

    Future<void> swipeTo(WidgetTester tester, int times) async {
      for (var i = 0; i < times; i++) {
        await swipeDeck(tester, -600);
        await tester.pumpAndSettle();
      }
    }

    List<bool> subs() => [
      for (final m in session.sent.whereType<StatsSub>()) m.on,
    ];

    testWidgets('a game starting switches to stats and back', (tester) async {
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      );
      session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(find.text('Game stats'), findsOneWidget);
      session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(find.text('Pinned'), findsOneWidget);
    });

    testWidgets('no jump back if you moved during the game', (tester) async {
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      );
      session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      await swipeDeck(tester, 600); // back to Windows
      await tester.pumpAndSettle();
      session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(find.text('Taskbar'), findsOneWidget);
    });

    testWidgets('stats_sub follows the stats page', (tester) async {
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      );
      expect(subs(), isEmpty);
      await swipeTo(tester, 2);
      expect(subs(), [true]);
      await swipeDeck(tester, 600);
      await tester.pumpAndSettle();
      expect(subs(), [true, false]);
    });

    testWidgets(
      'stays subscribed through a game, and again after a reconnect',
      (tester) async {
        await tester.pumpWidget(
          host(DeckView(session: session, layout: Layout.initial())),
        );
        session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
        await tester.pumpAndSettle();
        expect(subs(), [true]);
        session.state.value = LinkState.reconnecting;
        session.state.value = LinkState.connected;
        await tester.pump();
        expect(subs(), [true, true]);
        session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
        await tester.pumpAndSettle();
        expect(subs().last, isFalse);
      },
    );
  });

  /// The page wheel, from the title.
  Future<void> openWheel(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('page-title')));
    await tester.pumpAndSettle();
  }

  /// Taps a name on the dial: once to turn it to the bottom, and again to go.
  Future<void> pick(WidgetTester tester, String title) async {
    for (
      var i = 0;
      i < 2 && find.bySemanticsLabel('Open $title').evaluate().isEmpty;
      i++
    ) {
      // a few pages come round on both sides, so the same name can show twice
      await tester.tap(find.bySemanticsLabel(title).first, warnIfMissed: false);
      await tester.pumpAndSettle();
    }
    expect(
      find.bySemanticsLabel('Open $title'),
      findsOneWidget,
    ); // turned to the bottom
    await tester.tap(find.bySemanticsLabel('Open $title'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'the title opens the page wheel; a name on it goes to that page',
    (tester) async {
      useLandscapePhone(tester);
      final session = FakeSession();
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      );
      expect(deckPager, findsOneWidget);
      await openWheel(tester);
      expect(
        find.bySemanticsLabel('Open Pinned'),
        findsOneWidget,
      ); // the page you're on, in the middle
      expect(
        find.bySemanticsLabel('Now playing'),
        findsNothing,
      ); // no player open
      await pick(tester, 'Game stats');
      expect(find.text('Game stats'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Open Game stats'),
        findsNothing,
      ); // the dial has gone up
      session.media.value = const MediaState(
        state: 'paused',
        title: 'Song',
        artist: 'Band',
        app: 'Spotify',
        position: 0,
        duration: 0,
        canSeek: false,
      );
      await tester.pumpAndSettle();
      await openWheel(tester);
      await pick(tester, 'Now playing'); // a paused player is enough
      expect(find.text('Now playing'), findsWidgets);
    },
  );

  testWidgets(
    'spinning the wheel clicks as each name passes the middle, and settles on one',
    (tester) async {
      useLandscapePhone(tester);
      var clicks = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('deck/buzz'),
        (_) async {
          clicks++;
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('deck/buzz'),
          null,
        ),
      );
      final session = FakeSession();
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      );
      await openWheel(tester);
      final before = clicks;
      await tester.timedDragFrom(
        const Offset(445, 150),
        const Offset(-300, 0),
        const Duration(milliseconds: 400),
      ); // sideways, two names on
      await tester.pumpAndSettle();
      expect(clicks - before, 2);
      expect(find.bySemanticsLabel('Open Game stats'), findsOneWidget);
    },
  );

  testWidgets(
    'the dial goes round without end: past the last page comes the first, and back',
    (tester) async {
      useLandscapePhone(tester);
      final session = FakeSession();
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      ); // Pinned, Taskbar, Game stats
      await openWheel(tester);
      // one name back from the first: round to the last
      await tester.timedDragFrom(
        const Offset(300, 150),
        const Offset(202, 0),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Open Game stats'), findsOneWidget);
      // and on past the last: round to the first again
      await tester.timedDragFrom(
        const Offset(600, 150),
        const Offset(-202, 0),
        const Duration(milliseconds: 400),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Open Pinned'), findsOneWidget);
      // many turns in one direction keep going
      await tester.timedDragFrom(
        const Offset(800, 150),
        const Offset(-606, 0),
        const Duration(milliseconds: 600),
      );
      await tester.pumpAndSettle();
      final chosen = find.bySemanticsLabel(RegExp(r'^Open '));
      expect(
        chosen,
        findsOneWidget,
      ); // however far it went, one name is at the bottom
      await tester.tap(chosen);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancel'), findsNothing); // and it opens that page
    },
  );

  testWidgets(
    'with the dial open the volume keys spin it, and the page behind stays',
    (tester) async {
      useLandscapePhone(tester);
      final session = FakeSession();
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      ); // Pinned, Taskbar, Game stats
      await openWheel(tester);
      Future<void> key(int step) async {
        tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'deck/keys',
          const StandardMethodCodec().encodeMethodCall(
            MethodCall('page', step),
          ),
          (_) {},
        );
        await tester.pumpAndSettle();
      }

      await key(1);
      expect(find.bySemanticsLabel('Open Taskbar'), findsOneWidget);
      await key(1);
      await key(1); // round the end to the start
      expect(find.bySemanticsLabel('Open Pinned'), findsOneWidget);
      await key(-1); // and back round the other way
      expect(find.bySemanticsLabel('Open Game stats'), findsOneWidget);
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(
        find.text('Pinned'),
        findsOneWidget,
      ); // the deck itself never moved
      await key(1); // dial shut: the keys turn the deck's pages again
      expect(find.text('Taskbar'), findsOneWidget);
    },
  );

  testWidgets(
    "the page settings are a small icon in the dial's bottom right corner, and not in the title bar",
    (tester) async {
      useLandscapePhone(tester);
      final session = FakeSession();
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      );
      expect(
        find.byTooltip('Edit pages'),
        findsNothing,
      ); // not in the title bar any more
      await openWheel(tester);
      final icon = tester.getRect(find.byTooltip('Edit pages'));
      final screen = tester.getRect(find.byType(DeckView));
      expect(icon.width, lessThanOrEqualTo(48)); // small
      expect(icon.right, greaterThan(screen.right - 32));
      expect(icon.bottom, greaterThan(screen.bottom - 32));
      await tester.tap(find.byTooltip('Edit pages'));
      await tester.pumpAndSettle();
      expect(find.text('Done'), findsOneWidget); // the page editor opened
    },
  );

  testWidgets(
    'the cross in the middle of the dial cancels: back on the page you were on',
    (tester) async {
      useLandscapePhone(tester);
      final session = FakeSession();
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      );
      await openWheel(tester);
      await tester.tap(
        find.bySemanticsLabel('Taskbar').first,
        warnIfMissed: false,
      ); // turned, but not chosen
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Cancel'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Cancel'), findsNothing);
      expect(find.text('Pinned'), findsOneWidget); // still where it was
    },
  );

  testWidgets('tapping beside the wheel puts it away without moving', (
    tester,
  ) async {
    useLandscapePhone(tester);
    final session = FakeSession();
    await tester.pumpWidget(
      host(DeckView(session: session, layout: Layout.initial())),
    );
    await openWheel(tester);
    await tester.tapAt(const Offset(20, 300)); // beside the dial
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Open Pinned'), findsNothing);
    expect(find.text('Pinned'), findsOneWidget);
  });

  testWidgets(
    'picking a page on the wheel counts as moving: a game ending leaves you there',
    (tester) async {
      useLandscapePhone(tester);
      final session = FakeSession();
      await tester.pumpWidget(
        host(DeckView(session: session, layout: Layout.initial())),
      );
      session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      await openWheel(tester);
      await pick(tester, 'Taskbar');
      session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
      await tester.pumpAndSettle();
      expect(find.text('Taskbar'), findsOneWidget);
    },
  );

  testWidgets('the volume keys turn the pages, round the ends', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession();
    await tester.pumpWidget(
      host(DeckView(session: session, layout: Layout.initial())),
    );
    Future<void> key(int step) async {
      // not awaited: the reply comes once the page has turned, which needs the frames below
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'deck/keys',
        const StandardMethodCodec().encodeMethodCall(MethodCall('page', step)),
        (_) {},
      );
      await tester.pumpAndSettle();
    }

    await key(1);
    expect(find.text('Taskbar'), findsOneWidget);
    await key(1);
    expect(find.text('Game stats'), findsOneWidget);
    await key(1); // past the last: round to the first
    expect(find.text('Pinned'), findsOneWidget);
    await key(-1); // and back round
    expect(find.text('Game stats'), findsOneWidget);
    await key(-1);
    expect(find.text('Taskbar'), findsOneWidget);
  });

  testWidgets(
    "the pinned page has a second page of shortcuts, reached by scrolling up; sideways still turns the deck's pages",
    (tester) async {
      useLandscapePhone(tester);
      await tester.pumpWidget(
        host(DeckView(session: FakeSession(), layout: Layout.initial())),
      ); // Pinned, Taskbar, Game stats
      Future<void> fling(Offset by) async {
        await tester.fling(deckPager, by, 2000);
        await tester.pumpAndSettle();
      }

      expect(find.byKey(const ValueKey('shortcuts-0')), findsOneWidget);
      await fling(
        const Offset(0, -300),
      ); // up: the second page of shortcuts, still on Pinned
      expect(find.byKey(const ValueKey('shortcuts-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('shortcuts-0')), findsNothing);
      expect(find.text('Pinned'), findsOneWidget);
      await fling(const Offset(0, 300)); // down: back to the first
      expect(find.byKey(const ValueKey('shortcuts-0')), findsOneWidget);
      await fling(const Offset(0, 300)); // nothing past the first
      expect(find.byKey(const ValueKey('shortcuts-0')), findsOneWidget);
      await fling(
        const Offset(-600, 0),
      ); // sideways: one swipe to the deck's next page
      expect(find.text('Taskbar'), findsOneWidget);
    },
  );

  testWidgets(
    'an app pinned on the second page of shortcuts is kept in its place',
    (tester) async {
      useLandscapePhone(tester);
      final session = FakeSession()
        ..apps.value = const [AppItem(id: 'a1', name: 'Steam', icon: 'i')];
      final layout = Layout.initial();
      await tester.pumpWidget(host(DeckView(session: session, layout: layout)));
      await tester.fling(
        deckPager,
        const Offset(0, -300),
        2000,
      ); // up: the second page of shortcuts
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Pin an app here').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Steam'));
      await tester.pumpAndSettle();
      final tiles = layout.pages.first.tiles;
      expect(
        tiles,
        hasLength(11),
      ); // the first shortcut page's ten empty spots hold their places
      expect(tiles.last, isA<AppTile>());
      expect((tiles.last as AppTile).appId, 'a1');
    },
  );

  testWidgets('swiping the pages goes round without end', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(
      host(DeckView(session: FakeSession(), layout: Layout.initial())),
    ); // Pinned, Taskbar, Game stats
    Future<void> swipe(double dx) async {
      await swipeDeck(tester, dx);
      await tester.pumpAndSettle();
    }

    await swipe(600); // back from the first: the last
    expect(find.text('Game stats'), findsOneWidget);
    await swipe(-600); // on from the last: the first
    expect(find.text('Pinned'), findsOneWidget);
    for (var i = 0; i < 7; i++) {
      await swipe(-600);
    }
    expect(
      find.text('Taskbar'),
      findsOneWidget,
    ); // seven on from the first of three: the second
  });
}
