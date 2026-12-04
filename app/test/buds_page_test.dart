import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/buds_page.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  List<bool> subs() => [for (final m in session.sent.whereType<BudsSub>()) m.on];

  Future<void> show(WidgetTester tester, [BudsState? s]) async {
    useLandscapePhone(tester);
    session.buds.value = s;
    await tester.pumpWidget(host(BudsPage(session: session)));
  }

  testWidgets('shows each bud and the case, with where the buds are', (tester) async {
    await show(tester, const BudsState(name: "Archit's Buds2", connected: true, left: 80, right: 75, caseLevel: 60, leftPlace: 'out', rightPlace: 'ear'));
    expect(find.text("Archit's Buds2"), findsOneWidget);
    expect(find.text('Left · out'), findsOneWidget);
    expect(find.text('Right · in ear'), findsOneWidget);
    expect(find.text('Case'), findsOneWidget);
    expect(
      [
        for (final p in ['80%', '75%', '60%']) find.text(p).evaluate().length,
      ],
      [1, 1, 1],
    );
  });

  testWidgets('a level the buds did not report is a dash', (tester) async {
    await show(tester, const BudsState(name: 'Buds', connected: true, left: 100, right: 100));
    expect(find.text('—'), findsOneWidget); // the case
  });

  testWidgets('says so when nothing is connected, or the laptop has not answered', (tester) async {
    await show(tester);
    expect(find.text('Waiting for the laptop…'), findsOneWidget);
    session.buds.value = const BudsState();
    await tester.pump();
    expect(find.text('No Galaxy Buds are connected to the laptop'), findsOneWidget);
  });

  testWidgets('asks the laptop for the buds while shown, again after a reconnect, and stops after', (tester) async {
    await show(tester);
    expect(subs(), [true]);
    session.state.value = LinkState.reconnecting;
    session.state.value = LinkState.connected;
    expect(subs(), [true, true]);
    await tester.pumpWidget(host(const SizedBox()));
    expect(subs(), [true, true, false]);
  });

  test('the messages read and write as the laptop sends them', () {
    final m = Msg.parse('{"t":"buds_state","name":"Buds2","connected":true,"left":90,"right":null,"case":50,"leftPlace":"ear","rightPlace":"case"}') as BudsState;
    expect((m.left, m.right, m.caseLevel, m.rightPlace), (90, null, 50, 'case'));
    expect(const BudsSub(true).encode(), '{"t":"buds_sub","on":true}');
  });
}
