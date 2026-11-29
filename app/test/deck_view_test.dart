import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/deck_view.dart';

import 'fake_session.dart';

void main() {
  testWidgets('shows the first page of the layout, titled', (tester) async {
    final session = FakeSession();
    await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
    expect(find.text('Pinned'), findsOneWidget);
    expect(find.text('Pin apps'), findsOneWidget);
  });

  testWidgets('editing pages changes the deck and saves the layout', (tester) async {
    final session = FakeSession();
    await tester.pumpWidget(host(DeckView(session: session, layout: Layout.initial())));
    await tester.tap(find.byTooltip('Edit pages'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Remove Pinned'));
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Windows'), findsOneWidget); // now the first page
    // Store.save writing the file is covered in layout_test; here, the store got the new layout.
    expect(session.store.layout!.pages.map((p) => p.kind), [PageKind.windows, PageKind.stats]);
  });

  testWidgets('a long press on the page dots opens the editor', (tester) async {
    await tester.pumpWidget(host(DeckView(session: FakeSession(), layout: Layout.initial())));
    await tester.longPress(find.byTooltip('Pages'));
    await tester.pumpAndSettle();
    expect(find.text('Add page'), findsOneWidget);
  });
}
