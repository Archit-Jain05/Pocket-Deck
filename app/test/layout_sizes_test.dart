import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/connect_screen.dart';
import 'package:pocketdesk/layout.dart';
import 'package:pocketdesk/pages/deck_view.dart';
import 'package:pocketdesk/protocol/msg.dart';
import 'package:pocketdesk/session.dart';

import 'fake_session.dart';

/// Landscape, in logical pixels: an old small phone, common phones, a wide one, a tablet.
const sizes = [Size(640, 360), Size(732, 338), Size(832, 384), Size(932, 430), Size(1280, 800)];

/// The laptop with plenty to say, in long words.
FakeSession busy() {
  const long = 'Quarterly planning review and budget notes - Microsoft Edge';
  return FakeSession()
    ..windows.value = [for (var i = 0; i < 24; i++) win(i, long)]
    ..stats.value = const Stats(cpu: 100, gpu: 100, cpuTemp: 101, gpuTemp: 99, ramUsed: 63900000000, ramTotal: 64000000000, down: 987000000, up: 987000000, fps: 1000)
    ..media.value = const MediaState(state: 'playing', title: '$long $long', artist: long, app: 'Spotify', position: 3599, duration: 36000, canSeek: true, liked: true)
    ..volume.value = const VolumeState(level: 100, muted: false)
    ..controls.value = const SystemState(wifi: true, network: long, bluetooth: true, micMuted: true, batterySaver: true)
    ..buds.value = const BudsState(name: long, connected: true, left: 100, right: 100, caseLevel: 100);
}

/// A RenderFlex that overflows fails the test by itself; this only has to lay everything out.
void main() {
  setUpAll(() async {
    // The real font: the test one is far wider and would report overflows no phone has.
    final rubik = FontLoader('Rubik');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      rubik.addFont(File('assets/fonts/Rubik-$w.ttf').readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await rubik.load();
  });

  Future<void> show(WidgetTester tester, Size size, double text, Widget child) async {
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = size * 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: ThemeData(brightness: Brightness.dark, fontFamily: 'Rubik'),
      builder: (context, app) => MediaQuery(data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(text)), child: app!),
      home: Scaffold(body: child),
    ));
    await tester.pump(const Duration(seconds: 1));
  }

  for (final size in sizes) {
    for (final text in [1.0, 1.3]) {
      final at = '${size.width.toInt()}x${size.height.toInt()} text $text';
      for (final kind in PageKind.values) {
        testWidgets('${kind.name} page fits $at', (tester) async {
          final tiles = <Tile>[for (var i = 0; i < 12; i++) AppTile('a$i', 'A very long application name $i')];
          // The page under test first; the others are what every deck has.
          final layout = Layout([
            DeckPage(id: 'x', kind: kind, title: 'A rather long page name', tiles: tiles),
            DeckPage(id: 'stats', kind: PageKind.stats, title: 'Game stats'),
          ]);
          final session = busy()..state.value = LinkState.connected;
          await show(tester, size, text, DeckView(session: session, layout: layout));
          await tester.pumpWidget(const SizedBox());
          await tester.pump(const Duration(minutes: 1));
        });
      }
      testWidgets("phone's keyboard open fits $at", (tester) async {
        final session = FakeSession()..state.value = LinkState.connected; // no music: it would take the deck elsewhere
        final layout = Layout([DeckPage(id: 'k', kind: PageKind.keyboard, title: 'Keyboard'), DeckPage(id: 'stats', kind: PageKind.stats, title: 'Game stats')]);
        await show(tester, size, text, DeckView(session: session, layout: layout));
        await tester.tap(find.byTooltip("Phone's keyboard"));
        tester.view.viewInsets = FakeViewPadding(bottom: size.height); // half the screen, at 2x
        await tester.pump(const Duration(seconds: 1));
        // Turned upright: the same page, still typing.
        tester.view.physicalSize = size.flipped * 2;
        await tester.pump(const Duration(seconds: 1));
        expect(find.byType(TextField), findsOneWidget);
      });
      for (final state in [LinkState.searching, LinkState.reconnecting, LinkState.pairing]) {
        testWidgets('connect screen (${state.name}) fits $at', (tester) async {
          final session = FakeSession()..state.value = state;
          session.problem.value = 'read failed, socket might closed or timeout, read ret: -1';
          await show(tester, size, text, ConnectScreen(session: session));
        });
      }
    }
  }
}
