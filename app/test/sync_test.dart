import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/layout.dart';
import 'package:pocketdesk/session.dart';
import 'package:pocketdesk/sync.dart';

/// These talk to the real server (../server/server.mjs) on this machine, so what the
/// app sends and what the server expects can't drift apart.
void main() {
  late Process server;
  late String url;
  final dirs = <Directory>[];

  Store phone() {
    final d = Directory.systemTemp.createTempSync('pocketdesk-sync');
    dirs.add(d);
    return Store(File('${d.path}/pocketdesk.json'));
  }

  Future<Process> start(int port, String db) async {
    final p = await Process.start('node', ['../server/server.mjs'], environment: {'PORT': '$port', 'DB': db, 'NODE_NO_WARNINGS': '1'});
    final up = Completer<void>();
    p.stdout.transform(utf8.decoder).listen((t) {
      if (t.contains('listening') && !up.isCompleted) up.complete();
    });
    await up.future.timeout(const Duration(seconds: 15));
    return p;
  }

  late String db;
  setUpAll(() async {
    final d = Directory.systemTemp.createTempSync('pocketdesk-db');
    dirs.add(d);
    db = '${d.path}/test.db';
    url = 'http://127.0.0.1:18081';
    server = await start(18081, db);
  });
  tearDownAll(() async {
    server.kill();
    await server.exitCode;
    for (final d in dirs) {
      try {
        d.deleteSync(recursive: true);
      } on FileSystemException {
        // the server's file may still be closing
      }
    }
  });

  test('plain http is only for private addresses; https for the rest', () {
    expect(serverAllowed('https://desk.example.com'), isTrue);
    expect(serverAllowed('http://192.168.1.5:8081'), isTrue);
    expect(serverAllowed('http://100.84.1.2:8081'), isTrue);
    expect(serverAllowed('http://example.com'), isFalse);
    expect(serverAllowed('ftp://10.0.0.1'), isFalse);
    expect(serverAllowed('nonsense'), isFalse);
  });

  test('a proxy error page says the server is not running, not that the address is wrong', () async {
    final fake = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    fake.listen((r) {
      r.response
        ..statusCode = 502
        ..write('error code: 502')
        ..close();
    });
    addTearDown(() => fake.close(force: true));
    final s = Sync(phone());
    final problem = await s.signIn('http://127.0.0.1:${fake.port}', 'a@x.in', 'longenough', create: true, name: 'Archit');
    expect(problem, allOf(contains('isn\'t answering'), contains('502')));
    expect(s.signedIn, isFalse);
  });

  test('signed out, nothing happens and the leaderboard is blank', () async {
    final s = Sync(phone());
    expect(s.signedIn, isFalse);
    await s.syncNow();
    expect(await s.leaderboard(), isNull);
    expect(await s.submitScore(500), isFalse);
  });

  test('an account: sign up with an email and a name, settings follow it, scores rank', () async {
    final a = Sync(phone()), b = Sync(phone());
    expect(await a.signIn(url, 'a@x.in', 'longenough', create: true, name: 'Archit'), isNull);
    expect(a.store.syncName, 'Archit');
    expect(await b.signIn(url, 'b@x.in', 'longenough', create: true, name: 'Bhavya'), isNull);
    expect(await b.signIn(url, 'c@x.in', 'x', create: true, name: 'Cee'), contains('8 characters'));
    expect(await b.signIn(url, 'z@x.in', 'longenough', create: true, name: 'archit'), contains('taken'));
    expect(await b.signIn(url, 'a@x.in', 'wrongpass1', create: false), contains('Wrong email'));

    // Archit's settings change, and a second phone signed into the same account takes them.
    a.store.clockFace.value = 'dial';
    a.store.showLyrics.value = true;
    a.store.layout = Layout.initial();
    await a.store.save();
    await a.syncNow();
    final a2 = Sync(phone());
    expect(await a2.signIn(url, 'A@X.in', 'longenough', create: false), isNull);
    expect(a2.store.clockFace.value, 'dial');
    expect(a2.store.showLyrics.value, isTrue);
    expect(a2.store.layout?.pages.length, Layout.initial().pages.length);
    expect(a2.store.syncName, 'Archit');
    expect(a2.store.applied.value, 1); // the deck is told to rebuild

    // Then the second phone changes one, and the first takes it on its next sync.
    await Future<void>.delayed(const Duration(milliseconds: 5));
    a2.store.clockFace.value = 'flip';
    await a2.store.save();
    await a2.syncNow();
    await a.syncNow();
    expect(a.store.clockFace.value, 'flip');

    // Scores: the best goes up the moment it's set, and the board is in order.
    a.store.gameBest = 500;
    expect(await a.submitScore(500), isTrue);
    b.store.gameBest = 817;
    expect(await b.submitScore(817), isTrue);
    var board = (await a.leaderboard())!;
    expect(board.top.map((r) => '${r.name}:${r.score}:${r.me}'), ['Bhavya:817:false', 'Archit:500:true']);
    expect((board.rank, board.score), (2, 500));
    a.store.gameBest = 900;
    expect(await a.submitScore(900), isTrue);
    board = (await b.leaderboard())!;
    expect(board.top.first.name, 'Archit');
    expect(board.rank, 2);
  });

  test('with the server down the board is blank, and a new best waits to be sent', () async {
    final s = Sync(phone());
    expect(await s.signIn(url, 'd@x.in', 'longenough', create: true, name: 'Dee'), isNull);
    server.kill();
    await server.exitCode;
    s.store.gameBest = 1200;
    expect(await s.submitScore(1200), isFalse);
    expect(s.store.scoreSent, 0);
    expect(await s.leaderboard(), isNull);
    await s.syncNow();
    expect(s.error.value, contains('reach'));
    expect(s.signedIn, isTrue); // being offline never signs anyone out

    server = await start(18081, db);
    await s.syncNow();
    expect(s.error.value, isNull);
    expect(s.store.scoreSent, 1200);
    expect((await s.leaderboard())!.top.first.score, 1200);
  });

  test('signing out keeps the settings; deleting the account needs the password and frees the name', () async {
    final s = Sync(phone());
    expect(await s.signIn(url, 'e@x.in', 'longenough', create: true, name: 'Eve'), isNull);
    s.store.clockFace.value = 'dial';
    await s.signOut();
    expect(s.signedIn, isFalse);
    expect(s.store.clockFace.value, 'dial');
    expect(await s.signIn(url, 'e@x.in', 'longenough', create: false), isNull);
    expect(await s.deleteAccount('nope-nope1'), contains('Wrong password'));
    expect(s.signedIn, isTrue);
    expect(await s.deleteAccount('longenough'), isNull);
    expect(s.signedIn, isFalse);
    expect(await s.signIn(url, 'e2@x.in', 'longenough', create: true, name: 'Eve'), isNull);
  });
}
