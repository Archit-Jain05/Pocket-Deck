import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/edit/about_page.dart';

import 'fake_session.dart';

void main() {
  testWidgets('says what is kept and sent, and opens the policy', (tester) async {
    useLandscapePhone(tester);
    final opened = <String>[];
    await tester.pumpWidget(host(AboutPage(open: (url) async => opened.add(url))));
    expect(find.textContaining('Nothing leaves your phone except to your own laptop'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Privacy policy'), 100);
    await tester.ensureVisible(find.text('Privacy policy'));
    await tester.pump();
    await tester.tap(find.text('Privacy policy'));
    expect(opened, [privacyUrl]);
    await tester.scrollUntilVisible(find.text('Open source licences'), 100);
    await tester.ensureVisible(find.text('Open source licences'));
    await tester.pump();
    await tester.tap(find.text('Open source licences'));
    await tester.pumpAndSettle();
    expect(find.byType(LicensePage), findsOneWidget);
  });
}
