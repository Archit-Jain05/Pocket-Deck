import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'tcp_link.dart';

/// The iPhone's cable link. Apple's USB channel (usbmuxd) only lets the
/// computer connect to the phone, so the app listens on its own
/// 127.0.0.1:47321 and Desk connects in over the cable.
class UsbListen {
  UsbListen({this.port = 47321});
  final int port;

  ServerSocket? _server;
  final _arrived = Queue<Socket>();
  Completer<void>? _wake;

  /// The next connection from the computer, or an error after [within]
  /// (the session's loop then tries again).
  Future<TcpLink> accept({Duration within = const Duration(seconds: 3)}) async {
    await _listen();
    if (_arrived.isEmpty) {
      final wake = _wake = Completer<void>();
      await wake.future.timeout(within, onTimeout: () => throw const SocketException('No computer on the cable'));
    }
    // Only the newest counts: older ones are from attempts nobody took up.
    while (_arrived.length > 1) {
      _arrived.removeFirst().destroy();
    }
    return TcpLink.wrap(_arrived.removeFirst());
  }

  /// iOS takes listening sockets away while the app is in the background,
  /// so this listens again whenever the old one has ended.
  Future<void> _listen() async {
    if (_server != null) return;
    final server = _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, port, shared: true);
    server.listen(
      (s) {
        _arrived.add(s);
        _wake?.complete();
        _wake = null;
      },
      onError: (Object _) => _server = null,
      onDone: () => _server = null,
    );
  }
}
