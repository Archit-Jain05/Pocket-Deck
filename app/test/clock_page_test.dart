import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/main.dart';
import 'package:pocketdeck/pages/clock_look.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/pages/clock_page.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';
import 'package:pocketdeck/weather.dart';

import 'fake_session.dart';

void main() {
  late DateTime time;
  var builds = 0;

  setUp(() => time = DateTime(2026, 12, 1, 15, 5, 30));

  Widget clock({bool h24 = true, FakeSession? session}) => host(
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: h24),
        child: ClockPage(
          session: session ?? FakeSession(),
          now: () {
            builds++;
            return time;
          },
        ),
      ),
    ),
  );

  /// Moves the fake wall clock and the test's timers together.
  Future<void> pass(WidgetTester tester, Duration d) async {
    time = time.add(d);
    await tester.pump(d);
  }

  testWidgets('shows the time and the date, in 24-hour form', (tester) async {
    await tester.pumpWidget(clock());
    for (final text in ['15', '05', 'TUE', '1', 'DEC']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.bySemanticsLabel('15:05'), findsOneWidget);
  });

  testWidgets('the hours and minutes are two big cards across the top; the date is on small ones under them', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(clock());
    final hours = tester.getRect(find.text('15')), minutes = tester.getRect(find.text('05'));
    expect(hours.right, lessThanOrEqualTo(minutes.left));
    expect((hours.top - minutes.top).abs(), lessThan(2));
    for (final text in ['TUE', '1', 'DEC']) {
      expect(tester.getRect(find.text(text)).top, greaterThanOrEqualTo(minutes.bottom), reason: text);
      expect(tester.getRect(find.text(text)).height, lessThan(minutes.height / 2), reason: text);
    }
    expect(tester.getRect(find.text('TUE')).right, lessThanOrEqualTo(tester.getRect(find.text('1')).left));
    expect(tester.getRect(find.text('1')).right, lessThanOrEqualTo(tester.getRect(find.text('DEC')).left));
  });

  testWidgets('the laptop is named under the time', (tester) async {
    final session = FakeSession();
    await tester.pumpWidget(clock(session: session));
    session.laptop.value = 'LOQ';
    await tester.pump();
    expect(tester.getRect(find.text('LOQ')).top, greaterThanOrEqualTo(tester.getRect(find.text('15')).bottom));
  });

  testWidgets('a new minute flips over: the old and new show together as it turns, then only the new', (tester) async {
    time = DateTime(2026, 12, 1, 15, 5, 59);
    await tester.pumpWidget(clock());
    await pass(tester, const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('05'), findsWidgets); // the old top half, falling
    expect(find.text('06'), findsWidgets); // the new one behind it
    expect(find.text('15'), findsOneWidget); // the hour stays still
    await pass(tester, const Duration(seconds: 1));
    expect(find.text('05'), findsNothing);
    expect(find.text('06'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('with animations off, the new minute just shows', (tester) async {
    time = DateTime(2026, 12, 1, 15, 5, 59);
    await tester.pumpWidget(
      Builder(
        builder: (context) => MediaQuery(data: const MediaQueryData(disableAnimations: true), child: clock()),
      ),
    );
    await pass(tester, const Duration(seconds: 1));
    expect(find.text('05'), findsNothing);
    expect(find.text('06'), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  for (final (name, place) in const [('without', null), ('with', Place('London', 51.5, -0.1))]) {
    testWidgets('every colour $name weather is a blue, readable on black', (tester) async {
      final session = FakeSession()..laptop.value = 'LOQ';
      session.store.place = place;
      await tester.pumpWidget(host(ClockPage(session: session, fetch: (_) async => '{"current":{"temperature_2m":1},"daily":{"temperature_2m_max":[1,2]}}')));
      await tester.pump();
      expect(find.text('1°'), place == null ? findsNothing : findsOneWidget);
      final colours = <Color>{for (final icon in tester.widgetList<Icon>(find.byType(Icon))) icon.color!};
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
    for (final text in ['3', '05', 'PM']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // PM in the corner of the hours card
    expect(tester.getRect(find.text('PM')).bottom, lessThan(tester.getRect(find.text('3')).center.dy));
    expect(find.bySemanticsLabel('3:05 PM'), findsOneWidget);
  });

  testWidgets('the big figures are tabular and bold, in the normal font', (tester) async {
    await tester.pumpWidget(clock());
    for (final text in ['15', '05', '1']) {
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
    await pass(tester, const Duration(seconds: 1)); // the card turns over
    expect(find.text('06'), findsOneWidget);
    builds = 0;
    await pass(tester, const Duration(seconds: 58));
    expect(builds, 0);
    await pass(tester, const Duration(seconds: 1));
    await pass(tester, const Duration(seconds: 1));
    expect(find.text('07'), findsOneWidget);
  });

  testWidgets('catches up as soon as the app is back in front', (tester) async {
    await tester.pumpWidget(clock());
    time = time.add(const Duration(hours: 9)); // asleep: no timers ran
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1)); // the cards turn over
    for (final text in ['00', '05', 'WED', '2', 'DEC']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  for (final (name, size) in const [('phone', phoneLandscape), ('tablet', Size(1280, 800))]) {
    testWidgets('fills a $name on its side without scrolling', (tester) async {
      tester.view.physicalSize = size * tester.view.devicePixelRatio;
      addTearDown(tester.view.reset);
      time = DateTime(2026, 9, 30, 12, 59); // wide figures
      final session = FakeSession()..laptop.value = 'A-LAPTOP-WITH-A-REALLY-VERY-LONG-NAME-INDEED';
      await tester.pumpWidget(clock(h24: false, session: session));
      final hours = tester.getRect(find.text('12')), minutes = tester.getRect(find.text('59'));
      expect(minutes.height, greaterThan(size.height * 0.3)); // big
      expect(hours.width + minutes.width, greaterThan(size.width * 0.5));
      expect(minutes.right, lessThanOrEqualTo(size.width));
      expect(tester.getRect(find.text('30')).bottom, lessThanOrEqualTo(size.height));
      expect(tester.getRect(find.text(session.laptop.value!)).bottom, lessThanOrEqualTo(size.height));
      expect(find.byType(Scrollable), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a clock page can be added, and is saved and loaded', (tester) async {
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.tap(find.byKey(const ValueKey('page-title'))); // the page settings are in the page dial
    await tester.pumpAndSettle();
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

  testWidgets('on the clock the bar slides away, and a tap leaves it away', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession();
    await tester.pumpWidget(
      host(
        DeckView(
          session: session,
          layout: Layout([DeckPage(id: 'c', kind: PageKind.clock, title: 'Clock'), DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned')]),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    double bar() => tester.getSize(find.byKey(const ValueKey('deck-bar'))).height;
    expect(bar(), 0);
    await tester.tapAt(const Offset(400, 250));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(bar(), 0);
  });

  testWidgets('left alone the clock dims; a game still switches to stats and back', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession()..state.value = LinkState.connected;
    session.store.layout = Layout([DeckPage(id: 'c', kind: PageKind.clock, title: 'Clock'), DeckPage(id: 's', kind: PageKind.stats, title: 'Game stats')]);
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

  testWidgets('the dimmed clock sits exactly where the clock page does, even beside the camera', (tester) async {
    useLandscapePhone(tester);
    tester.view.padding = const FakeViewPadding(left: 120); // the camera's cut-out on its side
    final session = FakeSession()..state.value = LinkState.connected;
    session.store.layout = Layout([DeckPage(id: 'c', kind: PageKind.clock, title: 'Clock')]);
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.pump(const Duration(minutes: 3));
    final clocks = find.byType(ClockPage);
    expect(clocks, findsNWidgets(2));
    expect(tester.getRect(clocks.at(1)), tester.getRect(clocks.at(0)));
  });

  group('faces', () {
    const forecast = '{"current":{"temperature_2m":14.2,"weather_code":3},"daily":{"temperature_2m_max":[19,18],"temperature_2m_min":[11,10]}}';

    Future<FakeSession> show(WidgetTester tester, String face, {Place? place}) async {
      useLandscapePhone(tester);
      final session = FakeSession()
        ..store.clockFace.value = face
        ..store.place = place;
      session.widgets.batteries.value = const Batteries(
        pulse: true,
        items: [
          DeviceBattery(name: 'Phone', level: 80, kind: 'phone', charging: true),
          DeviceBattery(name: 'Buds', level: 40, kind: 'earbuds', charging: false),
        ],
      );
      session.controls.value = const SystemState(wifi: true, network: 'Home', bluetooth: true, micMuted: false, batterySaver: false);
      session.stats.value = const Stats(cpu: 37, gpu: 50, cpuTemp: 71, gpuTemp: 60, ramUsed: 8000000000, ramTotal: 16000000000, down: 0, up: 0, fps: null);
      await tester.pumpWidget(host(ClockPage(session: session, now: () => time, fetch: (_) async => forecast)));
      await tester.pump();
      await tester.pump();
      return session;
    }

    for (final face in faces.keys) {
      testWidgets('the $face face fills the phone on its side, cleanly', (tester) async {
        await show(tester, face, place: const Place('Pune', 18.5, 73.8));
        expect(tester.takeException(), isNull);
        await show(tester, face); // and with no city set
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a long press opens the editor: sideways for faces, up for settings, Done keeps it', (tester) async {
      final session = await show(tester, 'flip');
      await tester.longPress(find.byType(ClockPage));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Flip'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(-500, 0), 1500);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Digital'), findsOneWidget);
      await tester.fling(find.byType(PageView), const Offset(0, -300), 1500); // up: its colour
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Colour'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Colour ffff5a6e'));
      await tester.pump();
      await tester.fling(find.byType(PageView), const Offset(0, -300), 1500); // up again: 12 or 24 hours
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text('24-hour'));
      await tester.pump();
      await tester.tap(find.text('Done'));
      await tester.pump(const Duration(seconds: 1));
      expect(session.store.clockFace.value, 'digital');
      expect(find.text('Done'), findsNothing);
      final looks = session.store.clockLooks;
      expect(ClockLook.of('digital', looks['digital']).colour, const Color(0xFFFF5A6E));
      expect(ClockLook.of('digital', looks['digital']).hours, '24');
      expect(find.text('15:05'), findsOneWidget);
    });

    testWidgets('a custom colour: the rainbow swatch opens hue, strength and brightness sliders that change the face as you drag', (tester) async {
      final session = await show(tester, 'digital');
      await tester.longPress(find.byType(ClockPage));
      await tester.pumpAndSettle();
      await tester.fling(find.byType(PageView), const Offset(0, -300), 1500); // up: its colour
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel('Custom colour'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('Hue'), findsOneWidget);
      expect(find.bySemanticsLabel('Strength'), findsOneWidget);
      expect(find.bySemanticsLabel('Brightness'), findsOneWidget);
      Color colour() => ClockLook.of('digital', session.store.clockLooks['digital']).colour;
      final before = colour();
      // drag the hue strip a long way along: a different colour, and the face above shows it
      await tester.drag(find.bySemanticsLabel('Hue'), const Offset(300, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(colour(), isNot(before));
      final hue = HSVColor.fromColor(colour()).hue;
      // darker: brightness down to nothing
      await tester.drag(find.bySemanticsLabel('Brightness'), const Offset(-600, 0));
      await tester.pump(const Duration(milliseconds: 300));
      expect(HSVColor.fromColor(colour()).value, lessThan(0.2));
      expect(hue, isNot(HSVColor.fromColor(before).hue));
      // the tick goes back to the swatches, which now show the custom colour as chosen
      await tester.tap(find.byTooltip('Back to the colours'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.bySemanticsLabel('Custom colour in use'), findsOneWidget);
      expect(find.bySemanticsLabel('Hue'), findsNothing);
    });

    testWidgets('the weather face: the temperature, the sky, high and low, and a ring per device', (tester) async {
      await show(tester, 'weather', place: const Place('Pune', 18.5, 73.8));
      for (final text in ['Pune', '14°', 'Cloudy', 'H:19°  L:11°']) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.bySemanticsLabel('Phone: 80%, charging'), findsOneWidget);
      expect(find.bySemanticsLabel('Buds: 40%'), findsOneWidget);
    });

    testWidgets('the tiles face lights what is on, and a tap switches it', (tester) async {
      final session = await show(tester, 'tiles', place: const Place('Pune', 18.5, 73.8));
      expect(find.bySemanticsLabel('Wi-Fi: Home'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Mic: On'));
      expect(session.sent.whereType<SystemCmd>().map((c) => (c.op, c.value)), [('mic_mute', 1)]);
      expect(session.sent.whereType<SystemSub>().last.on, isTrue); // the laptop keeps sending their state
    });

    testWidgets('the analog face ticks each second', (tester) async {
      useLandscapePhone(tester);
      await tester.pumpWidget(clock(session: FakeSession()..store.clockFace.value = 'analog'));
      final before = builds;
      await pass(tester, const Duration(seconds: 3));
      expect(builds - before, greaterThanOrEqualTo(3));
    });
  });
}
