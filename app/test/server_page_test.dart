import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/server_page.dart';
import 'package:pocketdeck/server/server_client.dart';

import 'fake_session.dart';

class FakeKeys implements KeyStore {
  FakeKeys([this.key]);
  String? key;
  @override
  Future<String?> read() async => key;
  @override
  Future<void> write(String k) async => key = k;
  @override
  Future<void> delete() async => key = null;
}

const sample = {
  'v': 1,
  'status': 'Everything is running',
  'ok': true,
  'appsUp': 2,
  'appsTotal': 3,
  'sessions': 1,
  'freeMb': 812,
  'totalMb': 3906,
  'usedPct': 79,
  'tempC': 52.4,
  'diskUsedPct': 41,
  'diskErrors': 0,
  'backupAgo': '9 h ago',
  'backupOk': true,
  'attention': 1,
  'alert': 'Disk trend',
  'uptime': '10h 30m',
  'apps': 'Immich=running;n8n=running;MoneyMind=stopped',
  'alerts': '!Disk trend=2 h ago;Backup done=9 h ago',
};

void main() {
  late FakeSession session;
  setUp(() {
    session = FakeSession();
    session.store.serverAddress = 'homelab.example';
  });

  Future<void> show(
    WidgetTester tester,
    ServerFetch fetch, {
    FakeKeys? keys,
    List<String>? opened,
  }) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(
      host(
        ServerPage(
          session: session,
          keys: keys ?? FakeKeys('k1'),
          fetch: fetch,
          open: (u) async => opened?.add(u),
          every: const Duration(hours: 1),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  test(
    'the reading is parsed: apps not running come first, alerts keep their urgency',
    () {
      final s = ServerStatus.fromJson(sample);
      expect([for (final a in s.apps) a.name], ['MoneyMind', 'Immich', 'n8n']);
      expect(s.apps.first.state, 'stopped');
      expect(s.alerts.first.needsAttention, isTrue);
      expect(s.alerts.first.text, 'Disk trend');
      expect(s.alerts.first.when, '2 h ago');
      expect(s.alerts.last.needsAttention, isFalse);
      expect(s.tempC, 52.4);
      expect(() => ServerStatus.fromJson('nope'), throwsFormatException);
    },
  );

  test('addresses become base URLs', () {
    expect(normaliseAddress(' homelab.example/ '), 'https://homelab.example');
    expect(normaliseAddress('http://100.1.2.3'), 'http://100.1.2.3');
  });

  testWidgets('shows the status sentence, uptime, figures, apps and alerts', (
    tester,
  ) async {
    await show(tester, (_, _) async => ServerOk(ServerStatus.fromJson(sample)));
    expect(find.text('Everything is running'), findsOneWidget);
    expect(find.text('up 10h 30m'), findsOneWidget);
    expect(find.text('79%'), findsOneWidget);
    expect(find.text('52.4°C'), findsOneWidget);
    expect(find.text('9 h ago'), findsOneWidget);
    expect(find.text('MoneyMind'), findsOneWidget);
    expect(find.text('stopped'), findsOneWidget);
    expect(find.textContaining('Disk trend'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('MoneyMind')).dy,
      lessThan(tester.getTopLeft(find.text('Immich')).dy),
    );
  });

  testWidgets('sends the address and key it was given', (tester) async {
    final calls = <(String, String)>[];
    await show(tester, (a, k) async {
      calls.add((a, k));
      return const ServerDown();
    });
    expect(calls, [('homelab.example', 'k1')]);
  });

  testWidgets(
    'no key: asks for one, and saving it stores it and loads the server',
    (tester) async {
      final keys = FakeKeys();
      ServerFetch ok = (_, _) async => ServerOk(ServerStatus.fromJson(sample));
      await show(tester, ok, keys: keys);
      expect(find.text('Add a widget key'), findsOneWidget);
      await tester.tap(find.text('Set up'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('server-key')),
        '  secret  ',
      );
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(keys.key, 'secret');
      expect(find.text('Everything is running'), findsOneWidget);
    },
  );

  testWidgets('a key the dashboard turns down asks for a new one', (
    tester,
  ) async {
    await show(tester, (_, _) async => const ServerNeedsKey());
    expect(find.text('Add a widget key'), findsOneWidget);
    expect(find.textContaining('turned the key down'), findsOneWidget);
  });

  testWidgets('no answer says the server is down, and Try again asks again', (
    tester,
  ) async {
    var n = 0;
    await show(
      tester,
      (_, _) async => ++n == 1
          ? const ServerDown()
          : ServerOk(ServerStatus.fromJson(sample)),
    );
    expect(find.text('Server down'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Everything is running'), findsOneWidget);
  });

  testWidgets('Open dashboard opens its address', (tester) async {
    final opened = <String>[];
    await show(
      tester,
      (_, _) async => ServerOk(ServerStatus.fromJson(sample)),
      opened: opened,
    );
    await tester.tap(find.text('Open dashboard'));
    expect(opened, ['https://homelab.example']);
  });

  test(
    'fetchServer: sends the bearer key; 401 needs a key; silence is down',
    () async {
      HttpOverrides.global = null; // the test binding would otherwise answer every request itself
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      String? sentAuth;
      server.listen((req) async {
        sentAuth = req.headers.value('authorization');
        if (req.uri.path == '/api/widget' && sentAuth == 'Bearer good') {
          req.response.headers.contentType = ContentType.json;
          req.response.write(jsonEncode(sample));
        } else if (req.uri.path == '/api/widget') {
          req.response.statusCode = 401;
          req.response.write('{"error":"no"}');
        }
        await req.response.close();
      });
      final base = 'http://127.0.0.1:${server.port}';
      expect(await fetchServer(base, 'good'), isA<ServerOk>());
      expect(sentAuth, 'Bearer good');
      expect(await fetchServer(base, 'bad'), isA<ServerNeedsKey>());
      expect(
        await fetchServer(
          'http://127.0.0.1:1',
          'good',
          timeout: const Duration(seconds: 1),
        ),
        isA<ServerDown>(),
      );
    },
  );
}
