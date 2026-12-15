import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/link/link.dart';
import 'package:pocketdesk/protocol/msg.dart';
import 'package:pocketdesk/session.dart';

class FakeLink implements Link {
  final _in = StreamController<String>();
  final sent = <Msg>[];
  bool closed = false;

  @override
  Stream<String> get lines => _in.stream;
  @override
  void send(String line) => sent.add(Msg.parse(line));
  @override
  Future<void> close() async {
    closed = true;
    await _in.close();
  }

  void receive(Msg m) => _in.add(m.encode());
}

Future<void> settle() => Future.delayed(const Duration(milliseconds: 20));

void main() {
  late Directory dir;
  late Store store;
  late List<FakeLink> links;
  late Session session;

  Session make({Duration retry = const Duration(milliseconds: 10), Duration iconTimeout = const Duration(milliseconds: 50), Duration heartbeat = const Duration(seconds: 3), Duration deadAfter = const Duration(seconds: 9)}) =>
      Session(
        open: () async {
          final l = FakeLink();
          links.add(l);
          return l;
        },
        store: store,
        retry: retry,
        iconTimeout: iconTimeout,
        heartbeat: heartbeat,
        deadAfter: deadAfter,
      );

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('deck');
    store = Store(File('${dir.path}/store.json'))..device = 'S25';
    links = [];
    session = make();
  });

  tearDown(() async {
    session.stop();
    await dir.delete(recursive: true);
  });

  test('hello carries the saved token', () async {
    store.token = 'abc';
    session.start();
    await settle();
    final hello = links.single.sent.first as Hello;
    expect((hello.v, hello.device, hello.token), (1, 'S25', 'abc'));
  });

  test('denied pair moves to pairing and pair sends the code', () async {
    session.start();
    await settle();
    links.single.receive(const Denied('pair'));
    await settle();
    expect(session.state.value, LinkState.pairing);
    await session.pair('123456');
    final p = links.single.sent.last as Pair;
    expect((p.code, p.device), ('123456', 'S25'));
  });

  test('a wrong code is flagged, and cleared by the next try', () async {
    session.start();
    await settle();
    links.single.receive(const Denied('pair'));
    await settle();
    await session.pair('000000');
    links.single.receive(const Denied('pair'));
    await settle();
    expect(session.pairFailed.value, isTrue);
    await session.pair('123456');
    expect(session.pairFailed.value, isFalse);
  });

  test('a welcome keeps where that laptop is on Wi-Fi and Bluetooth, and one without forgets it', () async {
    session.start();
    await settle();
    const mac = WifiInfo(host: 'MacBook-Pro.local', addresses: ['192.168.0.239'], port: 47322, cert: 'AAAA');
    links.single.receive(const Welcome(v: 1, laptop: 'MacBook Pro', token: 'tok', wifi: mac, bluetooth: 'ABCD'));
    await settle();
    expect(store.wifi?.host, 'MacBook-Pro.local');
    expect(store.bluetooth, 'ABCD');
    links.single.receive(const Welcome(v: 1, laptop: 'LOQ', token: 'tok')); // a laptop that doesn't listen on the network
    await settle();
    expect(store.wifi, isNull);
    expect(store.bluetooth, isNull);
  });

  test('welcome stores the token and connects', () async {
    session.start();
    await settle();
    links.single.receive(const Welcome(v: 1, laptop: 'LOQ', token: 'tok'));
    await settle();
    expect(session.state.value, LinkState.connected);
    expect(session.laptop.value, 'LOQ');
    expect(store.token, 'tok');
    // The session saves in the background: wait for it to land.
    String? saved;
    for (var i = 0; i < 100 && saved != 'tok'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      if (store.file.existsSync()) saved = jsonDecode(await store.file.readAsString())['token'] as String?;
    }
    expect(saved, 'tok');
  });

  test('Session reconnects after the link closes', () async {
    session.start();
    await settle();
    links.single.receive(const Welcome(v: 1, laptop: 'LOQ', token: 'tok'));
    await settle();
    await links.single.close();
    await Future<void>.delayed(Duration.zero);
    expect(session.state.value, LinkState.reconnecting);
    await settle();
    expect(links, hasLength(2));
    expect((links.last.sent.first as Hello).token, 'tok');
    links.last.receive(const Welcome(v: 1, laptop: 'LOQ', token: 'tok'));
    await settle();
    expect(session.state.value, LinkState.connected);
  });

  test('a link that fails to open is retried, still searching', () async {
    var tries = 0;
    session = Session(
      open: () async {
        tries++;
        throw const SocketException('refused');
      },
      store: store,
      retry: const Duration(milliseconds: 5),
    );
    session.start();
    await settle();
    expect(tries, greaterThan(1));
    expect(session.state.value, LinkState.searching);
  });

  test('windows message updates the list', () async {
    session.start();
    await settle();
    links.single.receive(const Windows([WinItem(hwnd: 7, title: 'Chrome', exe: 'chrome.exe', icon: 'k', active: true, minimised: false)]));
    await settle();
    expect(session.windows.value.single.hwnd, 7);
  });

  test('icon request resolves when the icon arrives and times out to null', () async {
    session.start();
    await settle();
    final pending = session.icon('k1');
    await settle();
    expect(links.single.sent.whereType<IconGet>().single.key, 'k1');
    links.single.receive(IconMsg(key: 'k1', png: base64Encode([1, 2, 3])));
    expect(await pending, [1, 2, 3]);
    expect(await session.icon('k1'), [1, 2, 3]); // cached: no second request
    expect(links.single.sent.whereType<IconGet>(), hasLength(1));
    expect(await session.icon('never'), isNull);
  });

  test('icons are kept on the phone: the next run shows them without asking the laptop', () async {
    session.start();
    await settle();
    final pending = session.icon('k2');
    await settle();
    links.single.receive(IconMsg(key: 'k2', png: base64Encode([4, 5, 6])));
    expect(await pending, [4, 5, 6]);
    await settle(); // written in the background
    final next = make()..start();
    await settle();
    expect(await next.icon('k2'), [4, 5, 6]);
    expect(links.last.sent.whereType<IconGet>(), isEmpty);
  });

  test('messages from the laptop update their notifiers', () async {
    session.start();
    await settle();
    links.single
      ..receive(const VolumeState(level: 0.4, muted: true))
      ..receive(const Game(state: 'started', name: 'Doom', pid: 9))
      ..receive(const Stats(cpu: 12, ramUsed: 1, ramTotal: 2, down: 0, up: 0))
      ..receive(const SystemStats(cpuClock: 3000))
      ..receive(const Apps([AppItem(id: 'a', name: 'Notepad', icon: 'i')]));
    await settle();
    expect(session.volume.value!.muted, isTrue);
    expect(session.game.value!.name, 'Doom');
    expect(session.stats.value!.cpu, 12);
    expect(session.system.value!.cpuClock, 3000);
    expect(session.apps.value.single.name, 'Notepad');
  });

  test('overlapping saves all succeed and the last one wins', () async {
    final saves = <Future<void>>[];
    for (var i = 0; i < 20; i++) {
      store.token = 'tok$i';
      saves.add(store.save()); // the deck saves without waiting
    }
    await Future.wait(saves);
    expect((await Store.load(store.file)).token, 'tok19');
  });

  test('store round-trips through its file', () async {
    store
      ..token = 'tok'
      ..device = 'Tablet';
    await store.save();
    final again = await Store.load(store.file);
    expect((again.token, again.device), ('tok', 'Tablet'));
  });

  test('stats history replaces what the graph had', () async {
    Stats at(double cpu) => Stats(cpu: cpu, ramUsed: 1, ramTotal: 2, down: 0, up: 0);
    session.start();
    await settle();
    links.single.receive(at(1));
    links.single.receive(StatsHistory([at(2), at(3)]));
    await settle();
    expect(session.statsHistory.map((s) => s.cpu), [2, 3]);
  });

  test('refresh drops the link and connects again without waiting', () async {
    session = make(retry: const Duration(minutes: 1));
    session.start();
    await settle();
    session.reconnectNow();
    await settle();
    expect(links.first.closed, isTrue);
    expect(links.length, 2);
  });

  group('heartbeat', () {
    test('a link that never answers hello is dropped', () async {
      session = make(heartbeat: const Duration(milliseconds: 20), deadAfter: const Duration(milliseconds: 80));
      session.start();
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(links.first.closed, isTrue);
    });

    Future<FakeLink> up() async {
      session = make(heartbeat: const Duration(milliseconds: 20), deadAfter: const Duration(milliseconds: 80));
      session.start();
      await settle();
      return links.single;
    }

    test('pings the laptop while connected', () async {
      final l = await up();
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(l.sent.whereType<Ping>(), isNotEmpty);
    });

    test('a laptop that answered and then goes silent is dropped and reconnected', () async {
      final l = await up();
      l.receive(const Pong());
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(l.closed, isTrue);
      expect(links.length, greaterThan(1));
    });

    test('a laptop that answers hello but never pongs (an older Desk) is left alone', () async {
      final l = await up();
      l.receive(const Welcome(v: 1, laptop: 'LOQ', token: 'tok'));
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(l.closed, isFalse);
      expect(links.length, 1);
    });
  });
}
