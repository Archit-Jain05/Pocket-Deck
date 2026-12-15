import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'session.dart';

class SyncError implements Exception {
  SyncError(this.message, [this.status = 0]);
  final String message;
  final int status;
}

/// The PocketDesk server that accounts are made on. It is a public address, not a secret:
/// anyone may create an account there, and each account sees only its own data.
const pocketDeskServer = 'https://desk.architjain.in';

/// https, or plain http only to private addresses (home network, Tailscale) and this
/// phone itself. Enforced here because Dart's HttpClient ignores Android's cleartext setting.
bool serverAllowed(String url) {
  final u = Uri.tryParse(url.trim());
  if (u == null || u.host.isEmpty) return false;
  if (u.scheme == 'https') return true;
  if (u.scheme != 'http') return false;
  final ip = u.host.split('.').map(int.tryParse).toList();
  if (ip.length != 4 || ip.contains(null)) return false;
  final (a, b) = (ip[0]!, ip[1]!);
  return a == 10 || a == 127 || (a == 192 && b == 168) || (a == 172 && b >= 16 && b <= 31) || (a == 100 && b >= 64 && b <= 127);
}

class LeaderRow {
  const LeaderRow(this.name, this.score, this.me);
  final String name;
  final int score;
  final bool me;
}

class Leaderboard {
  const Leaderboard(this.top, this.rank, this.score);
  final List<LeaderRow> top;

  /// This account's place and score; null before its first score.
  final int? rank, score;
}

/// The optional account on a PocketDesk server: the settings follow it from phone to
/// phone (the newer copy wins) and each account's best Cat Hop score joins a
/// leaderboard. The app is whole without it: nothing here runs until you sign in.
class Sync {
  Sync(this.store) {
    store.onSettingsChanged = schedule;
  }
  final Store store;

  /// Why the last sync failed, or null.
  final error = ValueNotifier<String?>(null);

  /// When it last went through.
  final lastSynced = ValueNotifier<DateTime?>(null);

  /// Counts sign-ins and sign-outs, for screens that show the account.
  final account = ValueNotifier(0);

  Timer? _debounce;
  var _running = false;

  bool get signedIn => (store.syncToken ?? '').isNotEmpty;

  /// Sends the settings a few seconds after the last change, so a burst of edits is one trip.
  void schedule() {
    if (!signedIn) return;
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 5), syncNow);
  }

  static Future<Map<String, dynamic>> _request(String server, String method, String path, Object? body, String? token) async {
    if (!serverAllowed(server)) throw SyncError('Use an https address. Plain http only works on a home network or Tailscale.');
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.openUrl(method, Uri.parse(server.endsWith('/') ? server : '$server/').resolve('api/$path'));
      if (token != null) req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      if (body != null) {
        req.headers.contentType = ContentType.json;
        req.write(jsonEncode(body));
      }
      final res = await req.close().timeout(const Duration(seconds: 30));
      final text = await res.transform(utf8.decoder).join();
      // a proxy's own error page (Cloudflare's 502 when nothing is running behind the address) isn't JSON
      if (res.statusCode >= 500 && !text.trimLeft().startsWith('{')) {
        throw SyncError('That address is up, but your PocketDesk server isn\'t answering behind it (error ${res.statusCode}). Is it running?', res.statusCode);
      }
      final json = text.isEmpty ? <String, dynamic>{} : jsonDecode(text) as Map<String, dynamic>;
      if (res.statusCode != 200) throw SyncError(json['error'] as String? ?? 'The server answered ${res.statusCode}.', res.statusCode);
      return json;
    } on SyncError {
      rethrow;
    } on IOException {
      throw SyncError('Couldn\'t reach your server. Check the address and that it\'s running.');
    } on TimeoutException {
      throw SyncError('Your server took too long to answer.');
    } on FormatException {
      throw SyncError('That address answered, but it isn\'t a PocketDesk server.');
    } finally {
      client.close();
    }
  }

  /// A call as the signed-in account. A 401 means the server no longer knows this phone: sign out.
  Future<Map<String, dynamic>> _call(String method, String path, [Object? body]) async {
    try {
      return await _request(store.syncUrl ?? '', method, path, body, store.syncToken);
    } on SyncError catch (e) {
      if (e.status == 401) await _forget();
      rethrow;
    }
  }

  /// Signs in, or makes the account with [name] and (if the server wants one) its [invite] code,
  /// then runs a first sync. Null when it went through, or what went wrong.
  Future<String?> signIn(String server, String email, String password, {required bool create, String name = '', String invite = ''}) async {
    try {
      final r = await _request(server.trim(), 'POST', create ? 'signup' : 'login', {'email': email.trim(), 'password': password, if (create) 'name': name.trim(), if (create && invite.trim().isNotEmpty) 'invite': invite.trim()}, null);
      store
        ..syncUrl = server.trim()
        ..syncEmail = email.trim().toLowerCase()
        ..syncName = r['name'] as String?
        ..syncToken = r['token'] as String
        ..scoreSent = 0; // tell this server the best again
      await store.save();
      account.value++;
      await syncNow();
      return error.value;
    } on SyncError catch (e) {
      return e.message;
    }
  }

  Future<void> _forget() async {
    _debounce?.cancel();
    store
      ..syncToken = null
      ..syncName = null
      ..scoreSent = 0;
    error.value = null;
    lastSynced.value = null;
    await store.save();
    account.value++;
  }

  /// Signs this phone out. What's on the phone stays.
  Future<void> signOut() => _forget();

  /// Deletes the account on the server with its settings and score, then signs this phone out.
  /// Null once it's done, or what went wrong.
  Future<String?> deleteAccount(String password) async {
    if (!signedIn) return 'Sign in first.';
    try {
      await _call('POST', 'delete', {'password': password});
      await _forget();
      return null;
    } on SyncError catch (e) {
      return e.status == 404 ? 'Your server is an older version that can\'t do this yet.' : e.message;
    }
  }

  /// Sends this phone's settings and takes the server's if they're newer, and tells
  /// the server the best score if it doesn't have it yet. Safe any time; does nothing signed out.
  Future<void> syncNow() async {
    if (!signedIn || _running) return;
    _debounce?.cancel();
    _running = true;
    try {
      final r = await _call('POST', 'sync', {'updated': store.settingsUpdated, 'data': store.syncDoc()});
      final updated = r['updated'] as int;
      if (r['data'] is Map && updated > store.settingsUpdated) store.applySyncDoc(Map<String, Object?>.from(r['data'] as Map), updated);
      if (store.gameBest > store.scoreSent) await _sendScore(store.gameBest);
      error.value = null;
      lastSynced.value = DateTime.now();
    } on SyncError catch (e) {
      error.value = e.message;
    } on Object {
      error.value = 'Sync stopped partway. It will try again next time.';
    } finally {
      _running = false;
    }
  }

  Future<void> _sendScore(int score) async {
    await _call('POST', 'score', {'score': score});
    store.scoreSent = max(store.scoreSent, score);
    await store.save();
  }

  /// A new best, to the server right away so the board reorders. With the server down
  /// it stays unsent and goes with the next sync or leaderboard view. True when it got there.
  Future<bool> submitScore(int score) async {
    if (!signedIn) return false;
    try {
      await _sendScore(score);
      return true;
    } on Object {
      return false;
    }
  }

  /// The top scores, or null when you're signed out or the server can't be reached.
  Future<Leaderboard?> leaderboard() async {
    if (!signedIn) return null;
    try {
      if (store.gameBest > store.scoreSent) await _sendScore(store.gameBest); // so your row is current
    } on Object {
      // the board below says whether the server is there
    }
    try {
      final r = await _call('GET', 'leaderboard');
      final me = r['me'] as Map?;
      return Leaderboard(
        [for (final row in r['top'] as List) LeaderRow(row['name'] as String, row['score'] as int, row['me'] == true)],
        me?['rank'] as int?,
        me?['score'] as int?,
      );
    } on Object {
      return null;
    }
  }
}
