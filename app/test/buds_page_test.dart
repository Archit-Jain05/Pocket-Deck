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

  testWidgets('shows both buds as one battery, and the case when it reports', (tester) async {
    await show(tester, const BudsState(name: "Archit's Buds2", connected: true, left: 80, right: 70, caseLevel: 60));
    expect(find.text("Archit's Buds2"), findsNothing); // no name: the room goes to the controls
    expect(find.text('75%'), findsOneWidget); // the two buds together
    expect(find.text('Buds'), findsOneWidget);
    expect(find.text('60%'), findsOneWidget);
    expect(find.text('Case'), findsOneWidget);
  });

  testWidgets('one bud reporting is the number; a case that is not reporting is left out', (tester) async {
    await show(tester, const BudsState(name: 'Buds', connected: true, left: null, right: 90));
    expect(find.text('90%'), findsOneWidget);
    expect(find.text('Case'), findsNothing);
    expect(find.text('—'), findsNothing);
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

  testWidgets('the three noise buttons send the mode to the laptop', (tester) async {
    await show(tester, const BudsState(name: 'Buds', connected: true, left: 90, right: 90));
    session.sent.clear();
    for (final name in ['Noise cancelling', 'Ambient sound', 'Off']) {
      await tester.tap(find.text(name));
      await tester.pump();
    }
    expect([for (final m in session.sent.whereType<BudsCmd>()) (m.op, m.value)], [('noise', 1), ('noise', 2), ('noise', 0)]);
  });

  testWidgets('the equaliser is a dropdown showing the current preset, and sends the one picked', (tester) async {
    await show(tester, const BudsState(name: 'Buds', connected: true, left: 90, right: 90, equaliser: 3));
    expect(find.text('Dynamic'), findsOneWidget);
    session.sent.clear();
    await tester.tap(find.text('Dynamic'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bass boost').last);
    await tester.pumpAndSettle();
    expect([for (final m in session.sent.whereType<BudsCmd>()) (m.op, m.value)], [('equaliser', 1)]);
    expect(find.text('Bass boost'), findsOneWidget);
  });

  testWidgets('touch controls switch on and off', (tester) async {
    await show(tester, const BudsState(name: 'Buds', connected: true, left: 90, right: 90));
    session.sent.clear();
    await tester.tap(find.text('Touch controls'));
    await tester.pump();
    await tester.tap(find.text('Touch controls'));
    await tester.pump();
    expect([for (final m in session.sent.whereType<BudsCmd>()) (m.op, m.value)], [('touch', 0), ('touch', 1)]);
  });

  testWidgets('tells you when another program has the buds', (tester) async {
    await show(tester, const BudsState(name: 'Buds', connected: true, busy: true));
    expect(find.textContaining('Close it on the laptop'), findsOneWidget);
    expect(find.text('Off'), findsNothing); // no buttons that could not work
  });

  test('the messages read and write as the laptop sends them', () {
    final m = Msg.parse('{"t":"buds_state","name":"Buds2","connected":true,"left":90,"right":null,"case":50,"leftPlace":"ear","rightPlace":"case"}') as BudsState;
    expect((m.left, m.right, m.caseLevel, m.rightPlace), (90, null, 50, 'case'));
    expect(const BudsSub(true).encode(), '{"t":"buds_sub","on":true}');
    expect(const BudsCmd('noise', 2).encode(), '{"t":"buds_set","op":"noise","value":2}');
  });
}
