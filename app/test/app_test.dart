import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/main.dart';
import 'package:pocketdeck/pages/clock_page.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  testWidgets('searching shows the plug-in hint', (tester) async {
    await tester.pumpWidget(PocketDeck(session: FakeSession()));
    expect(find.text('Connect the phone to the laptop'), findsOneWidget);
  });

  testWidgets('pairing shows the code pad', (tester) async {
    final session = FakeSession()..state.value = LinkState.pairing;
    await tester.pumpWidget(PocketDeck(session: session));
    expect(find.text('Pair with the laptop'), findsOneWidget);
  });

  testWidgets('connected shows the deck', (tester) async {
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
    expect(find.byTooltip('Pin an app here'), findsNWidgets(10));
  });

  testWidgets('reconnecting keeps the deck on screen with a banner', (tester) async {
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
    session.state.value = LinkState.reconnecting;
    await tester.pump();
    expect(find.byTooltip('Pin an app here'), findsNWidgets(10));
    expect(find.text('Reconnecting…'), findsOneWidget);
    session.state.value = LinkState.connected;
    await tester.pump();
    expect(find.text('Reconnecting…'), findsNothing);
  });

  testWidgets('the connected deck dims when left alone, but not during a game', (tester) async {
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.pump(const Duration(minutes: 3));
    expect(find.byKey(const Key('burn-in-veil')), findsOneWidget);
    session.game.value = const Game(state: 'started', name: 'Doom', pid: 9);
    await tester.pump();
    expect(find.byKey(const Key('burn-in-veil')), findsNothing);
  });

  testWidgets('left alone, the app shows the dimmed clock; a touch returns to the deck', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.pump(const Duration(minutes: 3));
    expect(find.byType(ClockPage), findsOneWidget);
    expect(find.byKey(const Key('burn-in-veil')), findsOneWidget);
    await tester.tapAt(const Offset(400, 300));
    await tester.pump();
    expect(find.byType(ClockPage), findsNothing);
  });

  testWidgets('the clock also covers the trackpad when it is left alone', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.tap(find.byTooltip('Trackpad'));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(minutes: 3));
    expect(find.byType(ClockPage), findsOneWidget);
    await tester.tapAt(const Offset(400, 200));
    await tester.pump(const Duration(milliseconds: 400));
    expect(session.sent.whereType<MouseCmd>(), isEmpty);
  });

  testWidgets('the lock keeps the screen on the page, bright, until unlocked; it is remembered', (tester) async {
    useLandscapePhone(tester);
    final session = FakeSession()..state.value = LinkState.connected;
    await tester.pumpWidget(PocketDeck(session: session));
    await tester.tap(find.byTooltip('Keep the screen bright'));
    await tester.pump();
    expect(session.store.stayBright.value, isTrue);
    await tester.pump(const Duration(minutes: 10));
    expect(find.byKey(const Key('burn-in-veil')), findsNothing);
    expect(find.byType(ClockPage), findsNothing);
    await tester.tap(find.byTooltip('Let the screen dim'));
    await tester.pump(const Duration(minutes: 3));
    expect(find.byType(ClockPage), findsOneWidget);
  });
}
