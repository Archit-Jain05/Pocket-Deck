import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/link/bt_link.dart';
import 'package:pocketdeck/link/link.dart';
import 'package:pocketdeck/link/open_link.dart';
import 'package:pocketdeck/session.dart';

class FakeBtChannel implements BtChannel {
  final incomingBytes = StreamController<List<int>>();
  final written = <Uint8List>[];
  var connected = <String>[];
  var closed = false;
  var listenedBeforeConnect = false;
  Object? failConnect;

  @override
  Stream<List<int>> incoming() => incomingBytes.stream;

  @override
  Future<void> connect(String address) async {
    listenedBeforeConnect = incomingBytes.hasListener;
    if (failConnect case final e?) throw e;
    connected.add(address);
  }

  @override
  Future<void> write(Uint8List bytes) async => written.add(bytes);

  @override
  Future<void> close() async => closed = true;

  @override
  Future<List<(String, String)>> bonded() async => [('LOQ', 'AA:BB:CC:DD:EE:FF')];
}

class FakeLink implements Link {
  FakeLink(this.name);
  final String name;
  @override
  Stream<String> get lines => const Stream.empty();
  @override
  void send(String line) {}
  @override
  Future<void> close() async {}
}

void main() {
  test('bytes from the channel become lines', () async {
    final ch = FakeBtChannel();
    final link = await BtLink.connect('AA:BB', channel: ch);
    expect(ch.listenedBeforeConnect, isTrue); // nothing the laptop says first is lost
    final got = <String>[];
    final done = link.lines.forEach(got.add);
    ch.incomingBytes
      ..add(utf8.encode('{"t":"we'))
      ..add(utf8.encode('lcome"}\n{"t":"denied","reason":"pair"}\n'));
    await ch.incomingBytes.close();
    await done;
    expect(got, ['{"t":"welcome"}', '{"t":"denied","reason":"pair"}']);
  });

  test('send writes the line plus a newline as UTF-8', () async {
    final ch = FakeBtChannel();
    final link = await BtLink.connect('AA:BB', channel: ch);
    link.send('{"t":"keys","combo":"ctrl+é"}');
    await Future<void>.delayed(Duration.zero);
    expect(utf8.decode(ch.written.single), '{"t":"keys","combo":"ctrl+é"}\n');
  });

  test('channel done closes lines', () async {
    final ch = FakeBtChannel();
    final link = await BtLink.connect('AA:BB', channel: ch);
    final closed = Completer<void>();
    link.lines.listen(null, onDone: closed.complete);
    await ch.incomingBytes.close();
    await closed.future.timeout(const Duration(seconds: 1));
  });

  test('a failed connect throws and lets go of the channel', () async {
    final ch = FakeBtChannel()..failConnect = const SocketException('refused');
    await expectLater(BtLink.connect('AA:BB', channel: ch), throwsA(isA<SocketException>()));
    expect(ch.incomingBytes.hasListener, isFalse);
  });

  test('close closes the channel', () async {
    final ch = FakeBtChannel();
    await (await BtLink.connect('AA:BB', channel: ch)).close();
    expect(ch.closed, isTrue);
  });

  group('openLink', () {
    late Store store;
    setUp(() => store = Store(File('unused')));

    Future<Link> open({required bool usb, List<String>? btTried}) => openLink(
          store,
          usb: () async => usb ? FakeLink('usb') : throw const SocketException('no cable'),
          bluetooth: (address) async {
            btTried?.add(address);
            return FakeLink('bt');
          },
        );

    test('USB is always tried first', () async {
      store.btAddress = 'AA:BB';
      final tried = <String>[];
      expect((await open(usb: true, btTried: tried) as FakeLink).name, 'usb');
      expect(tried, isEmpty);
    });

    test('falls back to the chosen Bluetooth device', () async {
      store.btAddress = 'AA:BB';
      expect((await open(usb: false) as FakeLink).name, 'bt');
    });

    test('without a Bluetooth choice, the USB failure stands', () async {
      await expectLater(open(usb: false), throwsA(isA<SocketException>()));
    });
  });
}
