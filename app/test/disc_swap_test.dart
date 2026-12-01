import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/media_page.dart';
import 'package:pocketdeck/pages/turntable.dart';

import 'fake_session.dart';
import 'media_fakes.dart';

void main() {
  late FakeSession session;
  final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');
  setUp(() => session = FakeSession()
    ..iconBytes['art:a'] = png
    ..iconBytes['art:b'] = png);

  Future<void> open(WidgetTester tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(Padding(padding: const EdgeInsets.only(top: 56), child: MediaPage(session: session))));
    await tester.pump();
  }

  TurntableState deck(WidgetTester tester) => tester.state<TurntableState>(find.byType(Turntable));
  final out = find.byKey(const ValueKey('record-out'));
  final record = find.byKey(const ValueKey('record'));

  Future<void> run(WidgetTester tester, int ms) async {
    for (var i = 0; i < ms; i += 50) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('a new track takes the old record off and puts a new one on', (tester) async {
    session.media.value = media(art: 'art:a', position: 10, duration: 100);
    await open(tester);
    await run(tester, 200);
    final home = tester.getCenter(record);
    expect(out, findsNothing);
    expect(deck(tester).arm, greaterThan(Turntable.armStart));

    session.media.value = media(title: 'Next', art: 'art:b', position: 0, duration: 100);
    await tester.pump();
    await run(tester, 700);
    // half way: the old record is on its way off to the left, the new one coming down
    expect(out, findsOneWidget);
    expect(tester.getCenter(out).dx, lessThan(home.dx - 20));
    expect(tester.getCenter(record).dy, lessThan(home.dy - 2));
    expect(deck(tester).arm, lessThan(10)); // lifted out of the way

    await run(tester, 2000);
    expect(out, findsNothing);
    expect(tester.getCenter(record).dx, closeTo(home.dx, 0.5));
    expect(tester.getCenter(record).dy, closeTo(home.dy, 0.5));
    expect(deck(tester).artShown, 'art:b');
    expect(deck(tester).arm, greaterThanOrEqualTo(Turntable.armStart - 0.5));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('paused, the records still change, then everything comes to rest', (tester) async {
    session.media.value = media(state: 'paused', art: 'art:a');
    await open(tester);
    session.media.value = media(state: 'paused', title: 'Next', art: 'art:a');
    await tester.pump();
    await run(tester, 500);
    expect(out, findsOneWidget);
    await tester.pumpAndSettle();
    expect(out, findsNothing);
    expect(deck(tester).arm, 0);
  });

  testWidgets('no swap for a pause, a seek or a cover that arrives late', (tester) async {
    session.media.value = media(art: null);
    await open(tester);
    for (final m in [media(state: 'paused', art: null), media(position: 60, art: null), media(art: 'art:a')]) {
      session.media.value = m;
      await tester.pump();
      await run(tester, 300);
      expect(out, findsNothing);
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('skipping again mid-swap starts over cleanly', (tester) async {
    session.media.value = media(art: 'art:a');
    await open(tester);
    session.media.value = media(title: 'Two', art: 'art:b');
    await tester.pump();
    await run(tester, 600);
    session.media.value = media(title: 'Three', art: 'art:a');
    await tester.pump();
    await run(tester, 600);
    expect(out, findsOneWidget);
    await run(tester, 2000);
    expect(out, findsNothing);
    expect(deck(tester).artShown, 'art:a');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('reduced motion: the cover just changes', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    session.media.value = media(art: 'art:a');
    await open(tester);
    session.media.value = media(title: 'Next', art: 'art:b');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(out, findsNothing);
    expect(deck(tester).artShown, 'art:b');
    await tester.pumpWidget(const SizedBox());
  });
}
