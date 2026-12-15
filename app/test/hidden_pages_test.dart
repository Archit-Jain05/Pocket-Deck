import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/layout.dart';
import 'package:pocketdesk/pages/deck_view.dart';
import 'package:pocketdesk/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  MediaState song(String state) => MediaState(state: state, title: 'Song', artist: 'A', app: 'Spotify', position: 0, duration: 100, canSeek: true);
  Layout three() => Layout([
        DeckPage(id: 'c', kind: PageKind.clock, title: 'Time'),
        DeckPage(id: 'media', kind: PageKind.media, title: 'Music'),
        DeckPage(id: 'stats', kind: PageKind.stats, title: 'Stats', hidden: true),
        DeckPage(id: 'w', kind: PageKind.windows, title: 'Bar'),
      ]);

  Future<FakeSession> show(WidgetTester tester) async {
    useLandscapePhone(tester);
    final session = FakeSession();
    await tester.pumpWidget(host(DeckView(session: session, layout: three())));
    await tester.pump();
    return session;
  }

  String title(WidgetTester tester) => tester.widget<Text>(find.descendant(of: find.byKey(const ValueKey('page-title')), matching: find.byType(Text))).data!;

  test('hidden and the media page\'s place survive saving', () {
    final layout = Layout.fromJson(three().toJson())..addMediaPage();
    expect([for (final p in layout.pages) p.id], ['c', 'media', 'stats', 'w']);
    expect([for (final p in layout.pages) p.hidden], [false, false, true, false]);
  });

  testWidgets('a hidden page is skipped, and music shows its page where it was put', (tester) async {
    final session = await show(tester);
    await tester.fling(find.byType(PageView).first, const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    expect(title(tester), 'Bar'); // no music, stats hidden

    session.media.value = song('playing');
    await tester.pumpAndSettle();
    expect(title(tester), 'Music');
    await tester.fling(find.byType(PageView).first, const Offset(600, 0), 2000);
    await tester.pumpAndSettle();
    expect(title(tester), 'Time'); // second, after the clock

    session.media.value = null;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(title(tester), 'Time');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('music stopping goes back to the page it came from', (tester) async {
    final session = await show(tester);
    await tester.fling(find.byType(PageView).first, const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    session.media.value = song('playing');
    await tester.pumpAndSettle();
    session.media.value = null;
    await tester.pump(const Duration(minutes: 1));
    await tester.pumpAndSettle();
    expect(title(tester), 'Bar');
    await tester.pumpWidget(const SizedBox());
  });
}
