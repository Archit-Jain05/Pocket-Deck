import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/edit/account_page.dart';
import 'package:pocketdesk/pages/game_page.dart';
import 'package:pocketdesk/sync.dart';

import 'fake_session.dart';

class _Sync extends Sync {
  _Sync(super.store);
  Leaderboard? board;
  final sent = <int>[];

  @override
  Future<Leaderboard?> leaderboard() async => board;

  @override
  Future<bool> submitScore(int score) async {
    sent.add(score);
    return true;
  }
}

class _Session extends FakeSession {
  late final _sync = _Sync(store);
  @override
  Sync get sync => _sync;
  _Sync get fake => _sync;
}

void useLandscapePhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 2;
  tester.view.physicalSize = const Size(832, 330) * 2;
  addTearDown(tester.view.reset);
}

void main() {
  Future<_Session> open(WidgetTester tester, {bool signedIn = true, Leaderboard? board}) async {
    useLandscapePhone(tester);
    final session = _Session();
    if (signedIn) {
      session.store
        ..syncToken = 'token'
        ..syncName = 'Archit';
    }
    session.fake.board = board;
    await tester.pumpWidget(host(GamePage(session: session)));
    await tester.tap(find.byTooltip('Leaderboard'));
    await tester.pumpAndSettle();
    return session;
  }

  testWidgets('signed out, the leaderboard offers the account', (tester) async {
    await open(tester, signedIn: false);
    expect(find.text('Sign in or create account'), findsOneWidget);
    await tester.tap(find.text('Sign in or create account'));
    await tester.pumpAndSettle();
    expect(find.text('Account and leaderboard'), findsOneWidget);
    expect(find.textContaining('Optional.'), findsOneWidget);
  });

  testWidgets('signed in, it lists the best scores and marks yours', (tester) async {
    await open(tester, board: const Leaderboard([LeaderRow('Bhavya', 817, false), LeaderRow('Archit', 500, true)], 2, 500));
    expect(find.text('Leaderboard'), findsOneWidget);
    expect(find.text('Bhavya'), findsOneWidget);
    expect(find.text('817'), findsOneWidget);
    // the top three wear their badges instead of a number
    Finder badge(String place) => find.byWidgetPredicate((w) => w is Image && w.semanticLabel == '$place place');
    expect(badge('1st'), findsOneWidget);
    expect(badge('2nd'), findsOneWidget);
    expect(badge('3rd'), findsNothing);
    expect(find.text('#2'), findsNothing);
    expect(find.text('Sign in or create account'), findsNothing);
  });

  testWidgets('beyond the top, your own place shows below it', (tester) async {
    await open(tester, board: Leaderboard([for (var i = 0; i < 20; i++) LeaderRow('P$i', 9000 - i, false)], 37, 120));
    await tester.scrollUntilVisible(find.text('#37'), 80, scrollable: find.byType(Scrollable).last);
    expect(find.text('#37'), findsOneWidget);
    expect(find.text('120'), findsOneWidget);
  });

  testWidgets('with the server down the leaderboard is blank', (tester) async {
    await open(tester);
    expect(find.text('Leaderboard'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Sign in or create account'), findsNothing);
    expect(find.textContaining('reach'), findsNothing);
    expect(find.byType(ListTile), findsNothing);
  });

  testWidgets('a new best goes to the server the moment the run ends', (tester) async {
    useLandscapePhone(tester);
    final session = _Session()..store.gameBest = 1;
    await tester.pumpWidget(host(GamePage(session: session)));
    await tester.tap(find.text('Cat Hop: tap to jump'), warnIfMissed: false);
    for (var i = 0; i < 230; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(find.textContaining('Bonk!'), findsOneWidget);
    expect(session.fake.sent, [session.store.gameBest]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the account screen asks for a name only when creating one', (tester) async {
    useLandscapePhone(tester);
    final session = _Session();
    await tester.pumpWidget(host(AccountPage(sync: session.sync)));
    expect(find.widgetWithText(TextField, 'Name on the leaderboard'), findsNothing);
    await tester.tap(find.text('Create account').first);
    await tester.pumpAndSettle();
    final name = find.widgetWithText(TextField, 'Name on the leaderboard');
    await tester.scrollUntilVisible(name, 80, scrollable: find.byType(Scrollable).first);
    expect(name, findsOneWidget);
  });

  testWidgets('the account screen can be used upright, and goes back to landscape when left', (tester) async {
    useLandscapePhone(tester);
    final set = <List<Object?>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') set.add(call.arguments as List<Object?>);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    final session = _Session();
    await tester.pumpWidget(host(AccountPage(sync: session.sync)));
    expect(set.last, contains('DeviceOrientation.portraitUp'));
    await tester.pumpWidget(const SizedBox());
    expect(set.last, ['DeviceOrientation.landscapeLeft', 'DeviceOrientation.landscapeRight']);
  });

  testWidgets('the password can be shown and hidden with the eye', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(AccountPage(sync: _Session().sync)));
    await tester.scrollUntilVisible(find.byTooltip('Show password'), 80, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(find.byTooltip('Show password'));
    await tester.pump();
    bool hidden() => tester.widget<TextField>(find.widgetWithText(TextField, 'Password')).obscureText;
    expect(hidden(), isTrue);
    await tester.tap(find.byTooltip('Show password'));
    await tester.pump();
    expect(hidden(), isFalse);
    await tester.tap(find.byTooltip('Hide password'));
    await tester.pump();
    expect(hidden(), isTrue);
  });

  testWidgets('signed in, the account screen shows who and offers sync, sign out and delete', (tester) async {
    useLandscapePhone(tester);
    final session = _Session();
    session.store
      ..syncToken = 'token'
      ..syncName = 'Archit'
      ..syncEmail = 'a@x.in'
      ..syncUrl = 'https://desk.example';
    await tester.pumpWidget(host(AccountPage(sync: session.sync)));
    expect(find.text('Signed in as Archit'), findsOneWidget);
    expect(find.text('Sync now'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Delete account and synced data'), 80);
    expect(find.text('Delete account and synced data'), findsOneWidget);
  });
}
