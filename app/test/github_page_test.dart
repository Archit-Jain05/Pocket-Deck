import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/pages/github_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  final now = DateTime.utc(2026, 12, 1, 12);
  GitHubState state({int repos = 3}) => GitHubState(
        available: true,
        login: 'sam',
        total: 689,
        followers: 3,
        repoCount: repos,
        from: '2025-11-30',
        weeks: [for (var i = 0; i < 52; i++) '0123400', '041....'],
        repos: [
          for (var i = 1; i <= repos; i++)
            GitHubRepo(
                id: 'r$i', name: 'repo-$i', private: i == 2, stars: i == 1 ? 7 : 0, language: i == 3 ? null : 'Dart', color: i == 3 ? null : '#00B4AB', pushedAt: now.millisecondsSinceEpoch ~/ 1000 - 3600 * 50 * (i - 1) - 600),
        ],
      );

  Future<void> show(WidgetTester tester, {Size size = const Size(832, 384)}) async {
    tester.view.physicalSize = size * tester.view.devicePixelRatio;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(host(Padding(padding: const EdgeInsets.only(top: 56), child: GitHubPage(session: session, now: () => now))));
  }

  testWidgets('asks the laptop only while showing', (tester) async {
    await show(tester);
    expect(session.sent.whereType<WidgetSub>().map((s) => (s.widget, s.on)), [('github', true)]);
    expect(find.textContaining('Waiting'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(session.sent.whereType<WidgetSub>().last.on, isFalse);
  });

  testWidgets('shows the year of contributions and each repository', (tester) async {
    session.widgets.github.value = state();
    await show(tester);
    expect(find.text('sam'), findsOneWidget);
    expect(find.text('689 contributions in the last year'), findsOneWidget);
    expect(find.byType(ContributionGraph), findsOneWidget);
    for (final text in ['repo-1', 'repo-2', 'repo-3', 'Dec', '7']) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(find.text('Dart · today'), findsOneWidget);
    expect(find.text('Dart · 2 days ago'), findsOneWidget);
    expect(find.text('4 days ago'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Private')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap on a repository opens it on the laptop', (tester) async {
    session.widgets.github.value = state();
    await show(tester);
    await tester.tap(find.text('repo-2'));
    await tester.pump();
    expect(session.sent.whereType<RepoOpen>().single.id, 'r2');
    expect(find.textContaining('on the laptop'), findsOneWidget);
  });

  for (final size in [const Size(832, 384), const Size(740, 360), const Size(1280, 800)]) {
    testWidgets('graph on top, every repository below by scrolling, on $size', (tester) async {
      session.widgets.github.value = state(repos: 40);
      await show(tester, size: size);
      expect(tester.takeException(), isNull);
      final graph = tester.getRect(find.byType(ContributionGraph));
      expect(graph.width, lessThanOrEqualTo(size.width));
      expect(tester.getRect(find.text('repo-1')).top, greaterThanOrEqualTo(graph.bottom));
      expect(tester.getRect(find.text('repo-1')).bottom, lessThanOrEqualTo(size.height));
      await tester.scrollUntilVisible(find.text('repo-40'), 150, scrollable: find.byType(Scrollable).first);
      expect(tester.getRect(find.byType(ContributionGraph)), graph); // stays put
    });
  }

  testWidgets('says when the laptop cannot read GitHub', (tester) async {
    session.widgets.github.value = const GitHubState(available: false, login: '', total: 0, followers: 0, repoCount: 0, from: '', weeks: [], repos: []);
    await show(tester);
    expect(find.textContaining('gh auth login'), findsOneWidget);
  });

  testWidgets('is a page the deck can show', (tester) async {
    session.widgets.github.value = state();
    await tester.pumpWidget(host(DeckView(session: session, layout: Layout([DeckPage(id: 'g', kind: PageKind.github, title: 'GitHub')]))));
    expect(find.byType(GitHubPage), findsOneWidget);
    expect(Layout.fromJson(Layout([DeckPage(id: 'g', kind: PageKind.github, title: 'GitHub')]).toJson()).pages.single.kind, PageKind.github);
  });
}
