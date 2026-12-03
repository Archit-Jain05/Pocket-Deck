import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/link/link.dart';
import 'package:pocketdeck/link/open_link.dart';
import 'package:pocketdeck/link/wifi_link.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'bt_link_test.dart' show FakeLink;

/// A test-only certificate (never used outside these tests), as DER in base64.
String der(String pem) => pem.split('\n').where((l) => !l.startsWith('-----')).join();

void main() {
  group('the Mac over Wi-Fi', () {
    late SecureServerSocket server;
    late String cert;
    final heard = <String>[];

    setUp(() async {
      final pem = File('test/fixtures/wifi_test_cert.pem').readAsStringSync();
      cert = der(pem);
      final context = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(pem))
        ..usePrivateKeyBytes(File('test/fixtures/wifi_test_key.pem').readAsBytesSync());
      server = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, context);
      heard.clear();
      server.handleError((_) {}).listen((s) => s.cast<List<int>>().transform(utf8.decoder).transform(const LineSplitter()).listen((l) {
            heard.add(l);
            s.add(utf8.encode('{"t":"denied","reason":"pair"}\n'));
          }, onError: (_) {}));
    });
    tearDown(() => server.close());

    WifiInfo mac({String? withCert, String host = 'pocketdeck-test.invalid', List<String> addresses = const ['127.0.0.1']}) =>
        WifiInfo(host: host, addresses: addresses, port: server.port, cert: withCert ?? cert);

    test('talks to the Mac with the certificate it handed over, at an address when the name is unknown', () async {
      final link = await WifiLink.connect(mac());
      link.send('{"t":"hello"}');
      expect(await link.lines.first, contains('denied'));
      expect(heard, ['{"t":"hello"}']);
      await link.close();
    });

    test('anything with another certificate is refused before a word is sent', () async {
      final other = base64Decode(cert)..[40] ^= 1;
      await expectLater(WifiLink.connect(mac(withCert: base64Encode(other), host: '')), throwsA(isA<HandshakeException>()));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(heard, isEmpty);
    });

    test('nowhere to be found fails, so the cable can carry on', () async {
      await expectLater(WifiLink.connect(mac(addresses: []), timeout: const Duration(seconds: 1)), throwsA(anything));
    });
  });

  group('cable and Wi-Fi together', () {
    late Store store;
    late List<String> closed; // the links let go, by name
    late List<String> btTried; // where Bluetooth was asked to go
    setUp(() {
      store = Store(File('unused'));
      closed = [];
      btTried = [];
    });
    const here = WifiInfo(host: 'Mac.local', addresses: ['192.168.1.5'], port: 47322, cert: 'AAAA');

    Future<Link> after(int ms, String name, {bool fails = false}) async {
      await Future<void>.delayed(Duration(milliseconds: ms));
      if (fails) throw SocketException('no $name');
      return _Tracked(name, closed);
    }

    Future<Link> open({required Future<Link> Function() usb, Future<Link> Function()? wifi, List<String>? wifiTried}) => openLink(
          store,
          usb: usb,
          wifi: (w) {
            wifiTried?.add(w.host);
            return wifi!();
          },
          bluetooth: (address) async {
            btTried.add(address);
            return FakeLink('bt');
          },
        );

    test("Wi-Fi isn't tried until the Mac has said where it is", () async {
      final tried = <String>[];
      expect((await open(usb: () => after(0, 'usb'), wifiTried: tried) as FakeLink).name, 'usb');
      expect(tried, isEmpty);
    });

    test('whichever answers first is used, and the other is let go', () async {
      store.wifi = here;
      expect((await open(usb: () => after(300, 'usb'), wifi: () => after(10, 'wifi')) as FakeLink).name, 'wifi');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(closed, ['usb']);
      expect((await open(usb: () => after(10, 'usb'), wifi: () => after(300, 'wifi')) as FakeLink).name, 'usb');
    });

    test('one failing leaves the other; both failing falls back to Bluetooth', () async {
      store.wifi = here;
      expect((await open(usb: () => after(0, 'usb', fails: true), wifi: () => after(50, 'wifi')) as FakeLink).name, 'wifi');
      await expectLater(open(usb: () => after(0, 'usb', fails: true), wifi: () => after(0, 'wifi', fails: true)), throwsA(isA<SocketException>()));
      store.btAddress = 'AA:BB';
      expect((await open(usb: () => after(0, 'usb', fails: true), wifi: () => after(0, 'wifi', fails: true)) as FakeLink).name, 'bt');
    });

    test("an iPhone falls back to the Mac's Bluetooth service; a device picked on Android comes first", () async {
      const mac = '6F1A8F2E-0000-4000-8000-000000000001';
      store.bluetooth = mac;
      expect((await open(usb: () => after(0, 'usb', fails: true)) as FakeLink).name, 'bt');
      store.btAddress = 'AA:BB';
      await open(usb: () => after(0, 'usb', fails: true));
      expect(btTried, [mac, 'AA:BB']);
    });

    test('where the Mac is on the network and over Bluetooth is kept between runs', () async {
      final dir = await Directory.systemTemp.createTemp();
      addTearDown(() => dir.delete(recursive: true));
      final s = Store(File('${dir.path}/store.json'))
        ..wifi = here
        ..bluetooth = 'ABCD';
      await s.save();
      final loaded = await Store.load(s.file);
      final again = loaded.wifi!;
      expect([again.host, ...again.addresses, again.port, again.cert], [here.host, ...here.addresses, here.port, here.cert]);
      expect(loaded.bluetooth, 'ABCD');
    });
  });
}

class _Tracked extends FakeLink {
  _Tracked(super.name, this.closed);
  final List<String> closed;
  @override
  Future<void> close() async => closed.add(name);
}
