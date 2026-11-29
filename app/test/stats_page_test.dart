import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/look/look.dart';
import 'package:pocketdeck/pages/stats_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  Stats stats({double cpu = 37, double? gpu = 92, double? cpuTemp = 71, double? gpuTemp = 68, double? fps = 143}) => Stats(
        cpu: cpu,
        gpu: gpu,
        cpuTemp: cpuTemp,
        gpuTemp: gpuTemp,
        ramUsed: 12884901888,
        ramTotal: 25769803776,
        down: 1250000,
        up: 84000,
        fps: fps,
      );

  Color? colorOf(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style?.color;

  testWidgets('shows the figures', (tester) async {
    session.stats.value = stats();
    await tester.pumpWidget(host(StatsPage(session: session)));
    expect(find.text('143'), findsOneWidget); // fps
    expect(find.text('37%'), findsOneWidget);
    expect(find.text('92%'), findsOneWidget);
    expect(find.text('71°'), findsOneWidget);
    expect(find.text('10.0 Mb/s'), findsOneWidget); // 1.25 MB/s down
    expect(find.text('12.9 / 25.8 GB'), findsOneWidget);
  });

  testWidgets('missing figures show a dash, not 0', (tester) async {
    session.stats.value = stats(fps: null, cpuTemp: null, gpuTemp: null);
    await tester.pumpWidget(host(StatsPage(session: session)));
    expect(find.text('—'), findsNWidgets(3));
    expect(find.text('0'), findsNothing);
  });

  testWidgets('temperatures colour amber at 80 and red at 90', (tester) async {
    session.stats.value = stats(cpuTemp: 80, gpuTemp: 90);
    await tester.pumpWidget(host(StatsPage(session: session)));
    expect(colorOf(tester, '80°'), C.watch);
    expect(colorOf(tester, '90°'), C.error);
    session.stats.value = stats(cpuTemp: 79, gpuTemp: 50);
    await tester.pump();
    expect(colorOf(tester, '79°'), isNot(anyOf(C.watch, C.error)));
  });

  testWidgets("the game's name is on top while one is on", (tester) async {
    session.stats.value = stats();
    session.game.value = const Game(state: 'started', name: 'Cyberpunk2077', pid: 9);
    await tester.pumpWidget(host(StatsPage(session: session)));
    expect(find.text('Cyberpunk2077'), findsOneWidget);
    session.game.value = const Game(state: 'ended', name: 'Cyberpunk2077', pid: 9);
    await tester.pump();
    expect(find.text('Cyberpunk2077'), findsNothing);
  });

  testWidgets('before any stats it says so', (tester) async {
    await tester.pumpWidget(host(StatsPage(session: session)));
    expect(find.text('Waiting for the laptop…'), findsOneWidget);
  });

  for (final (name, size) in [('phone landscape', const Size(915, 412)), ('phone portrait', const Size(412, 915)), ('tablet', const Size(1280, 800))]) {
    testWidgets('fits a $name screen without overflow', (tester) async {
      tester.view.physicalSize = size * tester.view.devicePixelRatio;
      addTearDown(tester.view.reset);
      session.stats.value = stats();
      session.game.value = const Game(state: 'started', name: 'A game with a rather long name indeed', pid: 9);
      await tester.pumpWidget(host(StatsPage(session: session)));
      expect(tester.takeException(), isNull);
    });
  }
}
