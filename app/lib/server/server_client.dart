import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where the widget key lives: Android's Keystore-backed secure storage, never the
/// app's JSON file and never the repo. Behind an interface so tests can fake it.
abstract interface class KeyStore {
  Future<String?> read();
  Future<void> write(String key);
  Future<void> delete();
}

class SecureKeyStore implements KeyStore {
  const SecureKeyStore();
  static const _name = 'homelab_widget_key';
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read() => _storage.read(key: _name);
  @override
  Future<void> write(String key) => _storage.write(key: _name, value: key);
  @override
  Future<void> delete() => _storage.delete(key: _name);
}

/// One reading of the home server's /api/widget.
class ServerStatus {
  const ServerStatus({
    required this.status,
    required this.ok,
    required this.appsUp,
    required this.appsTotal,
    required this.sessions,
    required this.freeMb,
    required this.totalMb,
    required this.usedPct,
    required this.tempC,
    required this.diskUsedPct,
    required this.diskErrors,
    required this.backupAgo,
    required this.backupOk,
    required this.attention,
    required this.uptime,
    required this.apps,
    required this.alerts,
  });

  final String status, backupAgo, uptime;
  final bool ok, backupOk;
  final int appsUp, appsTotal, sessions, attention, diskErrors;
  final num freeMb, totalMb, usedPct, diskUsedPct;
  final num? tempC;

  /// Every app with its state ("running", "stopped"…), the ones not running first.
  final List<({String name, String state})> apps;

  /// Newest first; [needsAttention] is the leading "!".
  final List<({String text, String when, bool needsAttention})> alerts;

  static num _n(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

  /// "A=1;B=2" as pairs, split at the last "=" so a name may hold one.
  static List<(String, String)> _pairs(Object? v) => [
    for (final part in '${v ?? ''}'.split(';'))
      if (part.trim().isNotEmpty)
        (
          part.contains('=') ? part.substring(0, part.lastIndexOf('=')) : part,
          part.contains('=') ? part.substring(part.lastIndexOf('=') + 1) : '',
        ),
  ];

  /// Throws [FormatException] if [j] isn't what the dashboard sends.
  factory ServerStatus.fromJson(Object? j) {
    if (j is! Map<String, Object?>)
      throw const FormatException('not an object');
    final apps = [
      for (final (n, s) in _pairs(j['apps'])) (name: n.trim(), state: s.trim()),
    ];
    apps.sort(
      (a, b) => (a.state == 'running' ? 1 : 0).compareTo(
        b.state == 'running' ? 1 : 0,
      ),
    ); // stable
    return ServerStatus(
      status: '${j['status'] ?? ''}',
      ok: j['ok'] == true,
      appsUp: _n(j['appsUp']).toInt(),
      appsTotal: _n(j['appsTotal']).toInt(),
      sessions: _n(j['sessions']).toInt(),
      freeMb: _n(j['freeMb']),
      totalMb: _n(j['totalMb']),
      usedPct: _n(j['usedPct']),
      tempC: j['tempC'] == null ? null : _n(j['tempC']),
      diskUsedPct: _n(j['diskUsedPct']),
      diskErrors: _n(j['diskErrors']).toInt(),
      backupAgo: '${j['backupAgo'] ?? ''}',
      backupOk: j['backupOk'] == true,
      attention: _n(j['attention']).toInt(),
      uptime: '${j['uptime'] ?? ''}',
      apps: apps,
      alerts: [
        for (final (t, w) in _pairs(j['alerts']))
          (
            text: t.startsWith('!') ? t.substring(1).trim() : t.trim(),
            when: w.trim(),
            needsAttention: t.startsWith('!'),
          ),
      ],
    );
  }
}

sealed class ServerResult {
  const ServerResult();
}

class ServerOk extends ServerResult {
  const ServerOk(this.status);
  final ServerStatus status;
}

/// 401: no key, or it expired.
class ServerNeedsKey extends ServerResult {
  const ServerNeedsKey();
}

/// No answer in time, or an answer that isn't the dashboard's.
class ServerDown extends ServerResult {
  const ServerDown();
}

typedef ServerFetch = Future<ServerResult> Function(String address, String key);

/// "homelab.example.in" or "http://100.x.x.x/" as a clean base URL; https unless told otherwise.
String normaliseAddress(String address) {
  var a = address.trim();
  while (a.endsWith('/')) {
    a = a.substring(0, a.length - 1);
  }
  return a.contains('://') ? a : 'https://$a';
}

Future<ServerResult> fetchServer(
  String address,
  String key, {
  Duration timeout = const Duration(seconds: 8),
}) async {
  final client = HttpClient()..connectionTimeout = timeout;
  try {
    return await _get(client, address, key).timeout(timeout);
  } on Object {
    return const ServerDown(); // refused, unreachable, timed out, or not JSON
  } finally {
    client.close(force: true);
  }
}

Future<ServerResult> _get(HttpClient client, String address, String key) async {
  final request = await client.getUrl(
    Uri.parse('${normaliseAddress(address)}/api/widget'),
  );
  request.headers.set('Authorization', 'Bearer $key');
  final response = await request.close();
  final body = await response.transform(utf8.decoder).join();
  if (response.statusCode == 401) return const ServerNeedsKey();
  if (response.statusCode != 200) return const ServerDown();
  return ServerOk(ServerStatus.fromJson(jsonDecode(body)));
}
