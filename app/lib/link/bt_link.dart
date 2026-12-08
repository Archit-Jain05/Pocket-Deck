import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';

import '../protocol/line_codec.dart';
import 'link.dart';

/// The platform side of Bluetooth (BtLink.kt on Android, BtLink.swift on iOS),
/// behind an interface so tests can fake it.
abstract interface class BtChannel {
  /// Bytes from the laptop; done when the link drops. Listen before connecting.
  Stream<List<int>> incoming();
  Future<void> connect(String address);
  Future<void> write(Uint8List bytes);
  Future<void> close();

  /// Devices already paired in Android's Bluetooth settings: (name, address).
  Future<List<(String, String)>> bonded();
}

class PlatformBtChannel implements BtChannel {
  static const _methods = MethodChannel('deck/bt');
  static const _bytes = EventChannel('deck/bt/in');

  @override
  Stream<List<int>> incoming() => _bytes.receiveBroadcastStream().map((b) => b as Uint8List);

  @override
  Future<void> connect(String address) => _methods.invokeMethod('connect', address);

  @override
  Future<void> write(Uint8List bytes) => _methods.invokeMethod('write', bytes);

  @override
  Future<void> close() => _methods.invokeMethod('close');

  @override
  Future<List<(String, String)>> bonded() async => [
        for (final d in await _methods.invokeListMethod<Map<Object?, Object?>>('bonded') ?? const <Map<Object?, Object?>>[])
          ((d['name'] as String?) ?? '?', d['address'] as String),
      ];

  /// Asks for BLUETOOTH_CONNECT (Android 12+) if needed. True if allowed.
  static Future<bool> ensurePermission() async => await _methods.invokeMethod<bool>('permission') ?? false;
}

/// To the laptop over Bluetooth: on Android, RFCOMM to its "PocketDeck" service
/// on a device already paired in settings ([connect] takes its address); on an
/// iPhone, an L2CAP channel to the Mac advertising the service it named in
/// `welcome` ([connect] takes that service's ID).
class BtLink implements Link {
  BtLink._(this._channel, this._out, this._sub);
  final BtChannel _channel;
  final StreamController<String> _out;
  final StreamSubscription<List<int>> _sub;

  static Future<BtLink> connect(String address, {BtChannel? channel}) async {
    final ch = channel ?? PlatformBtChannel();
    final codec = LineCodec();
    final out = StreamController<String>();
    // Listening first: nothing the laptop sends is dropped while the socket opens.
    final sub = ch.incoming().listen(
      (bytes) {
        try {
          codec.add(bytes).forEach(out.add);
        } on FormatException catch (e) {
          out.addError(e);
          out.close();
        }
      },
      onError: (Object e) {
        out.addError(e);
        out.close();
      },
      onDone: out.close,
    );
    try {
      await ch.connect(address);
    } catch (_) {
      await sub.cancel();
      unawaited(out.close()); // nobody listens yet, so its done future would never come
      rethrow;
    }
    return BtLink._(ch, out, sub);
  }

  @override
  Stream<String> get lines => _out.stream;

  @override
  void send(String line) => _channel.write(utf8.encode('$line\n')).ignore();

  @override
  Future<void> close() async {
    await _sub.cancel();
    unawaited(_out.close()); // the session's read loop must end too, or it never reconnects
    await _channel.close();
  }
}
