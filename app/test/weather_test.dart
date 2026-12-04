import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/clock_page.dart';
import 'package:pocketdeck/session.dart';
import 'package:pocketdeck/weather.dart';

import 'fake_session.dart';

const london = Place('London', 51.5085, -0.1257);

String forecast({double temp = 17.6, double today = 20.2, double tomorrow = 18.4}) =>
    '{"current":{"temperature_2m":$temp},"daily":{"temperature_2m_max":[$today,$tomorrow]}}';

const matches = '{"results":['
    '{"name":"London","latitude":51.5085,"longitude":-0.1257,"admin1":"England","country":"United Kingdom"},'
    '{"name":"London","latitude":42.98,"longitude":-81.23,"admin1":"Ontario","country":"Canada"}]}';

void main() {
  group('Open-Meteo', () {
    test('a city search sends only the name, and gives the matches', () async {
      final asked = <Uri>[];
      final found = await searchPlaces('New York & co', (u) async {
        asked.add(u);
        return matches;
      });
      expect(asked.single.scheme, 'https');
      expect(asked.single.host, 'geocoding-api.open-meteo.com');
      expect(asked.single.path, '/v1/search');
      expect(asked.single.queryParameters, {'name': 'New York & co', 'count': '8'});
      expect(found!.map((m) => m.region), ['England, United Kingdom', 'Ontario, Canada']);
      expect(found.last.place.lat, 42.98);
    });

    test('no match is empty; offline or nonsense is null', () async {
      expect(await searchPlaces('x', (_) async => '{"generationtime_ms":0.1}'), isEmpty);
      expect(await searchPlaces('x', (_) async => null), isNull);
      expect(await searchPlaces('x', (_) async => '<html>'), isNull);
    });

    test('the low and the sky come with the forecast when it has them', () async {
      final w = await fetchWeather(london, (_) async => '{"current":{"temperature_2m":14,"weather_code":3},"daily":{"temperature_2m_max":[19,18],"temperature_2m_min":[11.4,10]}}');
      expect((w!.low, w.sky), (11.4, 'Cloudy'));
    });

    test('a forecast asks with the coordinates only', () async {
      final asked = <Uri>[];
      final w = await fetchWeather(london, (u) async {
        asked.add(u);
        return forecast();
      });
      expect(asked.single.scheme, 'https');
      expect(asked.single.host, 'api.open-meteo.com');
      expect(asked.single.queryParameters, {
        'latitude': '51.5085',
        'longitude': '-0.1257',
        'current': 'temperature_2m,weather_code',
        'daily': 'temperature_2m_max,temperature_2m_min',
        'timezone': 'auto',
        'forecast_days': '2',
      });
      expect((w!.temp, w.today, w.tomorrow), (17.6, 20.2, 18.4));
      expect((w.low, w.sky), (null, null)); // an answer without them still counts
    });

    test('a broken or missing forecast is null', () async {
      for (final body in [
        null,
        '',
        '[]',
        '{}',
        '{"current":{"temperature_2m":null},"daily":{"temperature_2m_max":[1,2]}}',
        '{"current":{"temperature_2m":1},"daily":{"temperature_2m_max":[1]}}',
      ]) {
        expect(await fetchWeather(london, (_) async => body), isNull, reason: '$body');
      }
    });

    test('the line compares the highs', () {
      expect(const Weather(0, 20, 18).outlook, 'Cooler tomorrow, with a high of 18°');
      expect(const Weather(0, 18, 21).outlook, 'Warmer tomorrow, with a high of 21°');
      expect(const Weather(0, 18.4, 17.8).outlook, 'Much the same tomorrow, with a high of 18°');
    });

    test('the city is kept in the store', () async {
      final dir = await Directory.systemTemp.createTemp('deck');
      addTearDown(() => dir.delete(recursive: true));
      final file = File('${dir.path}/s.json');
      await (Store(file)..place = london).save();
      final back = (await Store.load(file)).place!;
      expect((back.name, back.lat, back.lon), ('London', 51.5085, -0.1257));
      await file.writeAsString('{"token":"t","place":{"name":3}}');
      final damaged = await Store.load(file);
      expect((damaged.token, damaged.place), ('t', null));
    });
  });

  group('on the clock', () {
    late DateTime time;
    late FakeSession session;
    late List<Uri> asked;
    String? answer;

    setUp(() {
      time = DateTime(2026, 12, 1, 15, 5);
      session = FakeSession()..laptop.value = 'LOQ';
      asked = [];
      answer = forecast();
    });

    Widget clock({Fetch? fetch}) => host(ClockPage(
          session: session,
          now: () => time,
          fetch: fetch ??
              (u) async {
                asked.add(u);
                return u.host.startsWith('geocoding') ? matches : answer;
              },
        ));

    Future<void> pass(WidgetTester tester, int minutes) async {
      for (var i = 0; i < minutes; i++) {
        time = time.add(const Duration(minutes: 1));
        await tester.pump(const Duration(minutes: 1));
      }
      await tester.pump();
    }

    testWidgets('with no city: no network, no weather, a way to set one', (tester) async {
      await tester.pumpWidget(clock());
      await pass(tester, 40);
      expect(asked, isEmpty);
      expect(find.text('LOQ'), findsOneWidget);
      expect(find.text('Set city'), findsOneWidget);
    });

    testWidgets('with a city: place, temperature, outlook, and the time still big', (tester) async {
      useLandscapePhone(tester);
      session.store.place = london;
      await tester.pumpWidget(clock());
      await tester.pump();
      final minutes = tester.getRect(find.text('05'));
      // under the time; the place and temperature on the right
      for (final text in ['London', '18°', 'Cooler tomorrow, with a high of 18°']) {
        final r = tester.getRect(find.text(text));
        if (!text.startsWith('Cooler')) expect(r.left, greaterThanOrEqualTo(phoneLandscape.width / 2), reason: text);
        expect(r.right, lessThanOrEqualTo(phoneLandscape.width), reason: text);
        expect(r.top, greaterThanOrEqualTo(minutes.bottom), reason: text);
        expect(r.bottom, lessThanOrEqualTo(phoneLandscape.height), reason: text);
      }
      // The time stays the biggest thing.
      expect(minutes.height, greaterThan(tester.getRect(find.text('18°')).height * 2));
      expect(find.text('LOQ'), findsNothing); // the weather takes the caption's room
      expect(tester.takeException(), isNull);
    });

    testWidgets('a very long place name and negative figures still fit', (tester) async {
      useLandscapePhone(tester);
      session.store.place = const Place('Llanfairpwllgwyngyllgogerychwyrndrobwllllantysiliogogogoch', 1, 2);
      answer = forecast(temp: -40, today: -30, tomorrow: -41);
      await tester.pumpWidget(clock());
      await tester.pump();
      expect(find.text('-40°'), findsOneWidget);
      expect(tester.getRect(find.text(session.store.place!.name)).right, lessThanOrEqualTo(phoneLandscape.width));
      expect(tester.takeException(), isNull);
    });

    testWidgets('refreshes every 30 minutes, and keeps it while swiped away', (tester) async {
      session.store.place = london;
      await tester.pumpWidget(clock());
      await tester.pump();
      await pass(tester, 29);
      expect(asked, hasLength(1));
      answer = forecast(temp: 12);
      await pass(tester, 1);
      expect(asked, hasLength(2));
      expect(find.text('12°'), findsOneWidget);
      await tester.pumpWidget(const SizedBox()); // swiped away
      await pass(tester, 10);
      await tester.pumpWidget(clock());
      expect(find.text('12°'), findsOneWidget);
      expect(asked, hasLength(2));
      await tester.pumpWidget(const SizedBox());
      await pass(tester, 120);
      expect(asked, hasLength(2)); // nothing while it isn't showing
    });

    testWidgets('nothing is fetched while the app is in the background', (tester) async {
      session.store.place = london;
      await tester.pumpWidget(clock());
      await tester.pump();
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await pass(tester, 70);
      expect(asked, hasLength(1));
      for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      await tester.pump();
      await tester.pump();
      expect(asked, hasLength(2));
    });

    testWidgets('offline: just the clock; tries again soon; old weather goes after an hour', (tester) async {
      session.store.place = london;
      answer = null;
      await tester.pumpWidget(clock());
      await tester.pump();
      expect(find.textContaining('°'), findsNothing);
      expect(find.text('LOQ'), findsOneWidget);
      expect(find.byTooltip('Change city'), findsOneWidget);
      answer = forecast();
      await pass(tester, 5);
      expect(find.text('18°'), findsOneWidget);
      answer = null;
      await pass(tester, 59);
      expect(find.text('18°'), findsOneWidget);
      await pass(tester, 2);
      expect(find.textContaining('°'), findsNothing);
      expect(find.text('LOQ'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a fetcher that throws is the same as offline', (tester) async {
      session.store.place = london;
      await tester.pumpWidget(clock(fetch: (_) async => throw const SocketException('down')));
      await tester.pump();
      expect(find.bySemanticsLabel('3:05 PM'), findsOneWidget);
      expect(find.textContaining('°'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('search, pick a match, see its weather; then turn it off', (tester) async {
      useLandscapePhone(tester);
      await tester.pumpWidget(clock());
      await tester.tap(find.text('Set city'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'London');
      await tester.pump();
      expect(asked, isEmpty); // nothing goes out while typing
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ontario, Canada'));
      await tester.pumpAndSettle();
      expect(session.store.place!.lat, 42.98);
      expect(asked.last.queryParameters['latitude'], '42.98');
      expect(find.text('18°'), findsOneWidget);
      await tester.tap(find.text('London'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Turn weather off'));
      await tester.pumpAndSettle();
      expect(session.store.place, isNull);
      expect(find.textContaining('°'), findsNothing);
      expect(find.text('Set city'), findsOneWidget);
    });

    testWidgets('a late answer for the old city is ignored', (tester) async {
      session.store.place = london;
      final slow = Completer<String?>();
      await tester.pumpWidget(clock(fetch: (u) => u.queryParameters['latitude'] == '1.0' ? Future.value(forecast(temp: 5)) : slow.future));
      session.store.place = const Place('Elsewhere', 1, 2);
      await pass(tester, 1);
      slow.complete(forecast(temp: 30));
      await tester.pump();
      expect(find.text('5°'), findsOneWidget);
      expect(find.text('30°'), findsNothing);
    });

    testWidgets('the picker says when there is no match or no connection', (tester) async {
      String? reply = '{}';
      await tester.pumpWidget(clock(fetch: (_) async => reply));
      await tester.tap(find.text('Set city'));
      await tester.pumpAndSettle();
      Future<void> search() async {
        await tester.enterText(find.byType(TextField), 'Q');
        await tester.testTextInput.receiveAction(TextInputAction.search);
        await tester.pumpAndSettle();
      }

      await search();
      expect(find.text('No city by that name'), findsOneWidget);
      reply = null;
      await search();
      expect(find.text('Couldn’t reach the weather service'), findsOneWidget);
    });
  });
}
