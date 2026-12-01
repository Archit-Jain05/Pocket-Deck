import 'dart:convert';
import 'dart:io';

import '../protocol/line_codec.dart';
import 'link.dart';

/// The USB link: the laptop runs `adb reverse`, so its port is this phone's own 127.0.0.1.
class TcpLink implements Link {
  TcpLink._(this._socket) : lines = _socket.expand(LineCodec().add);
  final Socket _socket;

  static Future<TcpLink> connect({int port = 47321}) async {
    final s = await Socket.connect(InternetAddress.loopbackIPv4, port, timeout: const Duration(seconds: 2));
    return wrap(s);
  }

  /// A socket that's already open (on an iPhone, the computer connected in).
  static TcpLink wrap(Socket s) {
    s.setOption(SocketOption.tcpNoDelay, true);
    s.done.ignore(); // a dropped socket shows up as `lines` closing
    return TcpLink._(s);
  }

  @override
  final Stream<String> lines;

  @override
  void send(String line) {
    try {
      _socket.add(utf8.encode('$line\n'));
    } on StateError {
      // Already closed; the session is about to notice.
    }
  }

  @override
  Future<void> close() async => _socket.destroy();
}
