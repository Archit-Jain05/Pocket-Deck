import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/pages/cassette.dart';
import 'package:pocketdeck/pages/media_page.dart';
import 'package:pocketdeck/pages/turntable.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';
import 'media_fakes.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession()..store.cassette.value = true);

  final png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

  Future<void> open(WidgetTester tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(Padding(padding: const EdgeInsets.only(top: 56), child: MediaPage(session: session))));
  }

  CassetteState tape(WidgetTester tester) => tester.state<CassetteState>(find.byType(Cassette));

  Future<void> seconds(WidgetTester tester, double n) async {
    for (var i = 0; i < n * 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('the cassette carries the track, and a tap plays or pauses', (tester) async {
    session.media.value = media();
    await open(tester);
    expect(find.byType(Turntable), findsNothing);
    for (final text in [find.text('Weightless'), find.text('MARCONI UNION'), find.text('Spotify')]) {
      expect(find.descendant(of: find.byType(Cassette), matching: text), findsOneWidget);
    }
    await tester.tap(find.bySemanticsLabel('Cassette: tap to play or pause'));
    expect(session.sent.whereType<Media>().single.op, 'playpause');
    final card = tester.getRect(find.byKey(const ValueKey('cassette')));
    expect(card.width, closeTo(card.height, 0.5));
    await tester.pumpWidget(const SizedBox());
  });

  test('the tape winds from the left spool to the right, keeping its length', () {
    final (l0, r0) = Cassette.spools(0);
    final (l1, r1) = Cassette.spools(1);
    final (lh, rh) = Cassette.spools(0.5);
    expect((l0, r0), (Cassette.full, Cassette.core));
    expect((l1, r1), (Cassette.core, Cassette.full));
    expect(lh, closeTo(rh, 1e-9));
    double area(double r) => r * r - Cassette.core * Cassette.core;
    expect(area(lh) + area(rh), closeTo(area(Cassette.full), 1e-6));
    // both spools fit in the window side by side, however far along
    for (final p in [0.0, 0.3, 0.5, 0.7, 1.0]) {
      final (l, r) = Cassette.spools(p);
      expect(l + r, lessThan(Cassette.hubs[1].dx - Cassette.hubs[0].dx));
    }
  });

  testWidgets('the hubs turn while it plays, the near-empty one faster, and stop when paused', (tester) async {
    session.media.value = media(position: 30, duration: 480); // most of the tape still on the left
    await open(tester);
    await seconds(tester, 1);
    final left = tape(tester).leftTurn, right = tape(tester).rightTurn;
    expect(left, greaterThan(0));
    expect(right, greaterThan(left)); // the take-up spool is the small one
    session.media.value = media(state: 'paused', position: 31, duration: 480);
    await seconds(tester, 2);
    final stopped = tape(tester).leftTurn;
    await seconds(tester, 1);
    expect(tape(tester).leftTurn, stopped);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a new song drops the old tape and the next one falls in', (tester) async {
    session.iconBytes['art:x'] = png;
    session.media.value = media(title: 'One', art: 'art:x');
    await open(tester);
    await seconds(tester, 0.5);
    session.media.value = media(title: 'Two', art: 'art:x', position: 0);
    await tester.pump();
    await seconds(tester, 0.5);
    expect(find.byKey(const ValueKey('tape-out')), findsOneWidget); // on its way out
    expect(find.text('One'), findsWidgets);
    await seconds(tester, 1.5);
    expect(find.byKey(const ValueKey('tape-out')), findsNothing);
    expect(find.descendant(of: find.byType(Cassette), matching: find.text('Two')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a button flips between the record and the cassette, and the choice is kept', (tester) async {
    session.store.cassette.value = false;
    session.media.value = media(state: 'paused');
    await open(tester);
    expect(find.byType(Turntable), findsOneWidget);
    await tester.tap(find.byTooltip('Show the cassette'));
    await tester.pump();
    expect(find.byType(Cassette), findsOneWidget);
    expect(find.byType(Turntable), findsNothing);
    expect(session.store.cassette.value, isTrue);
    await tester.tap(find.byTooltip('Show the record'));
    await tester.pump();
    expect(find.byType(Turntable), findsOneWidget);
    expect(session.store.cassette.value, isFalse);
    await tester.pumpWidget(const SizedBox());
  });
}
