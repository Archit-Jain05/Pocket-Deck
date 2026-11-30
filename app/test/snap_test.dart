import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/windows_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;

  setUp(() => session = FakeSession()..windows.value = [win(7, 'Chrome'), win(8, 'Spotify')]);

  Future<TestGesture> pickUp(WidgetTester tester, String title) async {
    final g = await tester.startGesture(tester.getCenter(find.text(title)));
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    await g.moveBy(const Offset(0, 8)); // start dragging
    await tester.pump();
    return g;
  }

  testWidgets('dragging a taskbar tile shows snap layouts; dropping on one snaps that window', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(WindowsPage(session: session)));
    expect(find.bySemanticsLabel('Left half'), findsNothing);
    final g = await pickUp(tester, 'Chrome');
    expect(find.bySemanticsLabel('Left half'), findsOneWidget);
    expect(find.bySemanticsLabel('Full screen'), findsOneWidget);
    await g.moveTo(tester.getCenter(find.bySemanticsLabel('Left half')));
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    final cmd = session.sent.whereType<WindowCmd>().single;
    expect((cmd.hwnd, cmd.op), (7, 'left'));
    expect(find.bySemanticsLabel('Left half'), findsNothing); // the panel goes away
  });

  testWidgets('every layout can be reached', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(WindowsPage(session: session)));
    final g = await pickUp(tester, 'Spotify');
    for (final label in ['Right half', 'Top half', 'Bottom half', 'Top left', 'Top right', 'Bottom left', 'Bottom right', 'Middle third', 'Left two thirds', 'Right two thirds', 'Centre']) {
      expect(find.bySemanticsLabel(label), findsWidgets, reason: label);
    }
    await g.up();
    await tester.pumpAndSettle();
  });

  testWidgets('dropping outside the layouts snaps nothing', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(WindowsPage(session: session)));
    final g = await pickUp(tester, 'Chrome');
    await g.moveTo(const Offset(4, 4)); // the corner, off every zone
    await tester.pump();
    await g.up();
    await tester.pumpAndSettle();
    expect(session.sent.whereType<WindowCmd>(), isEmpty);
    expect(find.bySemanticsLabel('Left half'), findsNothing);
  });

  testWidgets('a tap still switches to the window', (tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(WindowsPage(session: session)));
    await tester.tap(find.text('Chrome'));
    expect(session.sent.whereType<WindowCmd>().single.op, 'toggle');
  });
}
