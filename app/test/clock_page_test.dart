import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/main.dart';
import 'package:pocketdeck/pages/clock_page.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';
import 'package:pocketdeck/weather.dart';

import 'fake_session.dart';

void main() {
  late DateTime time;
  var builds = 0;

  setUp(() => time = DateTime(2026, 12, 1, 15, 5, 30));

  Widget clock({bool h24 = true, FakeSession? session}) => host(Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: h24),
          child: ClockPage(
              session: session ?? FakeSession(),
              now: () {
                builds++;
                return time;
              }),
        ),
      ));

  /// Moves the fake wall clock and the test's timers together.
  Future<void> pass(WidgetTester tester, Duration d) async {
    time = time.add(d);
    await tester.pump(d);
  }

  testWidgets('shows the time and the date, in 24-hour form', (tester) async {
    await tester.pumpWidget(clock());
    expect(find.text('15:05'), findsOneWidget);
    expect(find.text('Tue Dec'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
  });

  testWidgets('the date is on the left half, the time on the right', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(clock());
    final middle = phoneLandscape.width / 2;
    expect(tester.getRect(find.text('Tue Dec')).right, lessThanOrEqualTo(middle));
    expect(tester.getRect(find.text('1')).right, lessThanOrEqualTo(middle));
    expect(tester.getRect(find.text('15:05')).left, greaterThanOrEqualTo(middle));
  });

  testWidgets('the laptop is named under the time', (tester) async {
    final session = FakeSession();
    await tester.pumpWidget(clock(session: session));
    session.laptop.value = 'LOQ';
    await tester.pump();
    expect(tester.getRect(find.text('LOQ')).top, greaterThanOrEqualTo(tester.getRect(find.text('15:05')).bottom));
  });

  for (final (name, place) in const [('without', null), ('with', Place('London', 51.5, -0.1))]) {
    testWidgets('every colour $name weather is a blue, readable on black', (tester) async {
      final session = FakeSession()..laptop.value = 'LOQ';
      session.store.place = place;
      await tester.pumpWidget(host(ClockPage(
          session: session, fetch: (_) async => '{"current":{"temperature_2m":1},"daily":{"temperature_2m_max":[1,2]}}')));
      await tester.pump();
      expect(find.text('1°'), place == null ? findsNothing : findsOneWidget);
      final colours = <Color>{
        for (final icon in tester.widgetList<Icon>(find.byType(Icon))) icon.color!,
      };
      for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
        text.text.visitChildren((span) {
          if (span.style?.color case final c?) colours.add(c);
          return true;
        });
      }
      expect(colours.length, greaterThanOrEqualTo(3));
      for (final c in colours) {
        expect(c.b, greaterThan(c.g), reason: '$c');
        expect(c.g, greaterThan(c.r), reason: '$c');
        expect((c.computeLuminance() + 0.05) / 0.05, greaterThanOrEqualTo(7), reason: '$c on black');
      }
    });
  }

  testWidgets('follows the 12-hour setting', (tester) async {
    await tester.pumpWidget(clock(h24: false));
    expect(find.text('3:05 PM'), findsOneWidget);
  });

  testWidgets('the big figures are tabular and bold, in the normal font', (tester) async {
    await tester.pumpWidget(clock());
    for (final text in ['15:05', '1']) {
      final style = tester.widget<Text>(find.text(text)).style!;
      expect(style.fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(style.fontWeight, FontWeight.w700);
      expect(style.fontFamily, isNot('Doto'));
    }
  });

  testWidgets('changes on the minute, and does nothing in between', (tester) async {
    await tester.pumpWidget(clock());
    builds = 0;
    await pass(tester, const Duration(seconds: 29));
    expect(builds, 0);
    expect(tester.binding.hasScheduledFrame, isFalse);
    await pass(tester, const Duration(seconds: 1));
    expect(find.text('15:06'), findsOneWidget);
    builds = 0;
    await pass(tester, const Duration(seconds: 59));
    expect(builds, 0);
    await pass(tester, const Duration(seconds: 1));
    expect(find.text('15:07'), findsOneWidget);
  });

  testWidgets('catches up as soon as the app is back in front', (tester) async {
    await tester.pumpWidget(clock());
    time = time.add(const Duration(hours: 9)); // asleep: no timers ran
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(find.text('00:05'), findsOneWidget);
    expect(find.text('Wed Dec'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
  });

  for (final (name, size) in const [('phone', phoneLandscape), ('tablet', Size(1280, 800))]) {
    testWidgets('fills a $name on its side without scrolling', (tester) async {
      tester.view.physicalSize = size * tester.view.devicePixelRatio;
      addTearDown(tester.view.reset);
      time = DateTime(2026, 9, 30, 12, 59); // wide figures
      final session = FakeSession()..laptop.value = 'A-LAPTOP-WITH-A-REALLY-VERY-LONG-NAME-INDEED';
      await tester.pumpWidget(clock(h24: false, session: session));
      final r = tester.getRect(find.text('12:59 PM'));
      expect(r.width, greaterThan(size.width * 0.35)); // fills its half
      expect(r.right, lessThanOrEqualTo(size.width));
      expect(tester.getRect(find.text('30')).height, greaterThan(size.height * 0.3));
      expect(tester.getRect(find.text(session.laptop.value!)).bottom, lessThanOrEqualTo(size.height));
      expect(find.byType(Scrollable), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a clock page can be added, and is saved and loaded', (tester) async {
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.tap(find.byTooltip('Edit pages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add page'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    final saved = Layout.fromJson(session.store.layout!.toJson());
    expect(saved.pages[saved.pages.length - 2].kind, PageKind.clock); // before Now playing, always last
  });

  testWidgets('left alone the clock dims; a game still switches to stats and back', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession()..state.value = LinkState.connected;
    session.store.layout = Layout([
      DeckPage(id: 'c', kind: PageKind.clock, title: 'Clock'),
      DeckPage(id: 's', kind: PageKind.stats, title: 'Game stats'),
    ]);
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.pump(const Duration(minutes: 3));
    expect(find.byKey(const Key('burn-in-veil')), findsOneWidget);
    expect(find.byType(ClockPage), findsNWidgets(2)); // the idle clock, over the clock page
    session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('burn-in-veil')), findsNothing);
    expect(find.text('Game stats'), findsOneWidget);
    session.game.value = const Game(state: 'ended', name: 'Doom', pid: 9);
    await tester.pumpAndSettle();
    expect(find.byType(ClockPage), findsOneWidget);
  });
}
