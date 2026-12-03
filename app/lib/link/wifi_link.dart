import 'dart:convert';
import 'dart:io';

import '../protocol/msg.dart' show WifiInfo;
import 'link.dart';
import 'tcp_link.dart';

/// The Mac over Wi-Fi: TLS to its name and its last known addresses, all
/// tried at once. Only the certificate the Mac handed over on the cable is
/// accepted, so nothing else on the network can read the link or stand in
/// for the Mac.
class WifiLink {
  static Future<Link> connect(WifiInfo w, {Duration timeout = const Duration(seconds: 3)}) async {
    final pinned = base64Decode(w.cert);
    bool isTheMac(X509Certificate c) => _same(c.der, pinned);
    final socket = await firstOf(
      [
        for (final host in {w.host, ...w.addresses})
          if (host.isNotEmpty) SecureSocket.connect(host, w.port, context: SecurityContext(withTrustedRoots: false), onBadCertificate: isTheMac, timeout: timeout),
      ],
      discard: (s) => s.destroy(),
    );
    return TcpLink.wrap(socket);
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
