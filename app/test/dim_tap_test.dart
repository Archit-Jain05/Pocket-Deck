import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/main.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  final veil = find.byKey(const Key('burn-in-veil'));

  for (final (name, hold) in [('a quick tap', Duration.zero), ('a slow press', const Duration(milliseconds: 300)), ('a long press', const Duration(seconds: 1))]) {
    testWidgets('on the idle clock, $name only brings the deck back; the next tap launches', (tester) async {
      useLandscapePhone(tester);
      final session = FakeSession()
        ..state.value = LinkState.connected
        ..apps.value = const [AppItem(id: 'a1', name: 'Steam', icon: 'i')];
      session.store.layout = Layout.initial()..pages.first.tiles = [const AppTile('a1', 'Steam')];
      await tester.pumpWidget(PocketDeck(session: session));
      await tester.pump(const Duration(minutes: 3));
      expect(veil, findsOneWidget);
      final tile = tester.getCenter(find.bySemanticsLabel('Steam'));

      final g = await tester.startGesture(tile);
      await tester.pump(hold);
      await g.up();
      await tester.pump(const Duration(milliseconds: 400));
      expect(veil, findsNothing);
      expect(session.sent.whereType<Launch>(), isEmpty);

      await tester.tapAt(tile);
      await tester.pump(const Duration(milliseconds: 400));
      expect(session.sent.whereType<Launch>(), hasLength(1));
    });
  }
}
