import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/windows_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;

  setUp(() => session = FakeSession());

  testWidgets('a tile per window with its title', (tester) async {
    session.windows.value = [win(1, 'Chrome'), win(2, 'Spotify'), win(3, 'Discord')];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    expect(find.text('Chrome'), findsOneWidget);
    expect(find.text('Spotify'), findsOneWidget);
    expect(find.text('Discord'), findsOneWidget);
  });

  testWidgets('the close button sends close for its handle, not toggle', (tester) async {
    session.windows.value = [win(1, 'Chrome'), win(42, 'Spotify')];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    await tester.tap(find.byTooltip('Close Spotify'));
    final cmd = session.sent.single as WindowCmd;
    expect((cmd.hwnd, cmd.op), (42, 'close'));
  });

  testWidgets('pressing a tile or its x vibrates', (tester) async {
    final buzzes = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), (call) async {
      buzzes.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), null));
    session.windows.value = [win(1, 'Chrome')];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    await tester.tap(find.text('Chrome'));
    await tester.tap(find.byTooltip('Close Chrome'));
    expect(buzzes, ['click', 'click']);
  });

  testWidgets('tapping a tile sends toggle for its handle', (tester) async {
    session.windows.value = [win(1, 'Chrome'), win(42, 'Spotify')];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    await tester.tap(find.text('Spotify'));
    final cmd = session.sent.single as WindowCmd;
    expect((cmd.hwnd, cmd.op), (42, 'toggle'));
  });

  testWidgets('the active window is marked', (tester) async {
    session.windows.value = [win(1, 'Chrome', active: true), win(2, 'Spotify')];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    expect(tester.getSemantics(find.text('Chrome')), isSemantics(isSelected: true));
    expect(tester.getSemantics(find.text('Spotify')), isSemantics(isSelected: false));
  });

  testWidgets('a minimised window is dimmed', (tester) async {
    session.windows.value = [win(1, 'Chrome'), win(2, 'Spotify', minimised: true)];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    double opacityOf(String t) => tester.widget<Opacity>(find.ancestor(of: find.text(t), matching: find.byType(Opacity)).first).opacity;
    expect(opacityOf('Spotify'), lessThan(1));
    expect(opacityOf('Chrome'), 1);
  });

  testWidgets('a 2000-character title is cut off with an ellipsis and does not overflow', (tester) async {
    final long = 'Very long window title ' * 87;
    session.windows.value = [win(1, long), win(2, 'नमस्ते 🎮 — Ünïcode')];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    expect(tester.takeException(), isNull);
    final text = tester.widget<Text>(find.text(long));
    expect((text.overflow, text.maxLines), (TextOverflow.ellipsis, 2));
    expect(find.text('नमस्ते 🎮 — Ünïcode'), findsOneWidget);
  });

  testWidgets('no windows says so', (tester) async {
    await tester.pumpWidget(host(WindowsPage(session: session)));
    expect(find.text('No open windows'), findsOneWidget);
  });

  testWidgets('the list follows the laptop', (tester) async {
    session.windows.value = [win(1, 'Chrome')];
    await tester.pumpWidget(host(WindowsPage(session: session)));
    session.windows.value = [win(2, 'Spotify')];
    await tester.pump();
    expect(find.text('Chrome'), findsNothing);
    expect(find.text('Spotify'), findsOneWidget);
  });
}
