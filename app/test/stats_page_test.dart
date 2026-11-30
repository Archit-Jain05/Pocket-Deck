import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/look/look.dart';
import 'package:pocketdeck/pages/deck_view.dart';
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

  const system = SystemStats(
    cores: [10, 20, 30, 40],
    cpuClock: 3802,
    commitUsed: 19327352832,
    commitLimit: 34359738368,
    pageFile: 3.4,
    gpuClock: 1305,
    gpuMemClock: 8001,
    gpuMemUsed: 2300000000,
    gpuMemTotal: 6400000000,
    gpuPower: 45.4,
    gpuPowerLimit: 95,
    disks: [DiskItem(name: 'C:', used: 365000000000, total: 448000000000, read: 7300000, write: 1800000)],
    nets: [NetItem(name: 'vEthernet', down: 0, up: 0), NetItem(name: 'WiFi', down: 250000, up: 125000)],
    temps: [TempItem(name: 'Disk 0', c: 62)],
    fans: [FanItem(name: 'CPU', rpm: 2300)],
    battery: BatteryItem(percent: 84, charging: true, plugged: true, watts: 45.5, minutes: 98),
    frameMsMax: 12.25,
  );

  /// As bad as a laptop gets: everything long and plentiful.
  final crowded = SystemStats(
    cores: [for (var i = 0; i < 32; i++) (i * 3).toDouble()],
    cpuClock: 5400,
    commitUsed: 99000000000,
    commitLimit: 128000000000,
    pageFile: 100,
    gpuClock: 3000,
    gpuMemClock: 10000,
    gpuMemUsed: 15000000000,
    gpuMemTotal: 16000000000,
    gpuPower: 175,
    gpuPowerLimit: 175,
    disks: [for (var i = 0; i < 6; i++) DiskItem(name: '${'CDEFGH'[i]}:', used: 3900000000000, total: 4000000000000, read: 999000000, write: 999000000)],
    nets: [for (var i = 0; i < 6; i++) NetItem(name: 'A network adapter with a very long name $i', down: 125000000, up: 125000000)],
    temps: [for (var i = 0; i < 6; i++) TempItem(name: 'Disk $i', c: 99)],
    fans: const [FanItem(name: 'CPU', rpm: 6500), FanItem(name: 'GPU', rpm: 6500), FanItem(name: 'System', rpm: 6500)],
    battery: const BatteryItem(percent: 100, charging: false, plugged: false, watts: -135.5, minutes: 6000),
    frameMsMax: 999.9,
  );

  Color? colorOf(WidgetTester tester, String text) => tester.widget<Text>(find.text(text)).style?.color;

  Future<void> show(WidgetTester tester, {SystemStats? sys = system, Stats? s}) async {
    useLandscapePhone(tester);
    session.stats.value = s ?? stats();
    session.system.value = sys;
    await tester.pumpWidget(host(StatsPage(session: session)));
  }

  testWidgets('shows every metric', (tester) async {
    await show(tester);
    for (final text in [
      '143', '7.0 ms', '12.3 ms', // FPS and frame times
      '37%', '71°', '3.80 GHz', // CPU
      '92%', '68°', '1305 MHz', '8001 MHz', '2.3 / 6.4 GB', '45 / 95 W', // GPU
      '50%', '12.9 / 25.8 GB', '19.3 / 34.4 GB', '3%', // memory
      'C:  365 / 448 GB', 'R 7.3  W 1.8', // disks
      '↓ 10.0  ↑ 0.7', 'WiFi', '↓ 2.0  ↑ 1.0', 'vEthernet', // network
      'Disk 0', '62°', 'CPU fan', '2300 rpm', // temperatures and fans
      '84%', 'Charging', '+45.5 W', 'Time to full', '1 h 38 min', // battery
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('the busiest adapter is listed first', (tester) async {
    await show(tester);
    expect(tester.getTopLeft(find.text('WiFi')).dy, lessThan(tester.getTopLeft(find.text('vEthernet')).dy));
  });

  testWidgets('missing figures show a dash, not 0', (tester) async {
    await show(tester, sys: null, s: stats(gpu: null, cpuTemp: null, gpuTemp: null, fps: null));
    expect(find.text('0'), findsNothing);
    expect(find.text('0%'), findsNothing);
    // FPS and both frame times; CPU temp and clock; GPU load, temp and four rows; commit and page file;
    // disks, adapters, drive temps and fans; battery percent, state, rate and time.
    expect(find.text('—'), findsNWidgets(21));
  });

  testWidgets('a sleeping GPU says so', (tester) async {
    await show(tester, sys: const SystemStats(gpuAsleep: true), s: stats(gpu: null, gpuTemp: null));
    expect(find.text('Asleep'), findsOneWidget);
  });

  testWidgets('on battery it says what is left', (tester) async {
    await show(tester, sys: const SystemStats(battery: BatteryItem(percent: 55, charging: false, plugged: false, watts: -18, minutes: 45)));
    for (final text in ['On battery', '-18.0 W', 'Time left', '45 min']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
  });

  testWidgets('temperatures colour amber at 80 and red at 90', (tester) async {
    await show(tester, s: stats(cpuTemp: 80, gpuTemp: 90));
    expect(colorOf(tester, '80°'), C.watch);
    expect(colorOf(tester, '90°'), C.error);
    session.stats.value = stats(cpuTemp: 79, gpuTemp: 50);
    await tester.pump();
    expect(colorOf(tester, '79°'), isNot(anyOf(C.watch, C.error)));
  });

  testWidgets('numbers are in the normal font, never the dotted one', (tester) async {
    await show(tester);
    for (final text in tester.widgetList<Text>(find.byType(Text))) {
      expect(text.style?.fontFamily, isNot('Doto'), reason: text.data);
    }
  });

  testWidgets("the game's name shows while one is on", (tester) async {
    await show(tester);
    session.game.value = const Game(state: 'started', name: 'Cyberpunk2077', pid: 9);
    await tester.pump();
    expect(find.text('Cyberpunk2077'), findsOneWidget);
    session.game.value = const Game(state: 'ended', name: 'Cyberpunk2077', pid: 9);
    await tester.pump();
    expect(find.text('Cyberpunk2077'), findsNothing);
  });

  testWidgets('system figures arriving redraw the page', (tester) async {
    await show(tester, sys: null);
    session.system.value = system;
    await tester.pump();
    expect(find.text('3.80 GHz'), findsOneWidget);
  });

  testWidgets('before any stats it says so', (tester) async {
    await tester.pumpWidget(host(StatsPage(session: session)));
    expect(find.text('Waiting for the laptop…'), findsOneWidget);
  });

  for (final (name, size) in [
    ('phone landscape', phoneLandscape),
    ('phone landscape beside the camera', const Size(840, 390)),
    ('phone portrait', const Size(412, 915)),
    ('tablet', const Size(1280, 800)),
  ]) {
    for (final (load, sys) in [('empty', null), ('typical', system), ('crowded', crowded)]) {
      testWidgets('the deck fits every panel on a $name screen, $load, without scrolling', (tester) async {
        tester.view.physicalSize = size * tester.view.devicePixelRatio;
        addTearDown(tester.view.reset);
        session.stats.value = stats();
        session.system.value = sys;
        session.game.value = const Game(state: 'started', name: 'A game with a rather long name indeed', pid: 9);
        await tester.pumpWidget(host(DeckView(session: session, layout: Layout([DeckPage(id: 's', kind: PageKind.stats, title: 'Game stats')]))));
        expect(tester.takeException(), isNull);
        expect(find.descendant(of: find.byType(StatsPage), matching: find.byType(Scrollable)), findsNothing);
        final panels = find.descendant(of: find.byType(StatsPage), matching: find.byType(Glass));
        expect(panels, findsNWidgets(8));
        for (var i = 0; i < 8; i++) {
          final r = tester.getRect(panels.at(i));
          expect(r.right, lessThanOrEqualTo(size.width + 0.01));
          expect(r.bottom, lessThanOrEqualTo(size.height + 0.01));
        }
      });
    }
  }
}
