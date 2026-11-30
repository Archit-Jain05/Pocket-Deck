import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/main.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  testWidgets('searching shows the plug-in hint', (tester) async {
    await tester.pumpWidget(PocketDeck(session: FakeSession()));
    expect(find.text('Plug the phone into the laptop'), findsOneWidget);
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
}
