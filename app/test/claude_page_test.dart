import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/claude_page.dart';
import 'package:pocketdeck/protocol/msg.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession());

  const accounts = AiLimits(available: true, accounts: [
    AiAccount(number: 1, name: 'sam', active: true, fiveHour: AiWindow(pct: 39), week: AiWindow(pct: 13)),
    AiAccount(number: 2, name: 'alex', active: false),
  ]);
  ClaudeState projects(int n) => ClaudeState([for (var i = 1; i <= n; i++) ClaudeProject(id: 'p$i', name: 'Project $i')]);

  Future<void> show(WidgetTester tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(ClaudePage(session: session)));
  }

  testWidgets('asks the laptop for accounts and projects while showing, and stops after', (tester) async {
    await show(tester);
    expect({for (final s in session.sent.whereType<WidgetSub>()) (s.widget, s.on)}, {('ai', true), ('claude', true)});
    session.sent.clear();
    await tester.pumpWidget(const SizedBox());
    expect({for (final s in session.sent.whereType<WidgetSub>()) (s.widget, s.on)}, {('ai', false), ('claude', false)});
  });

  testWidgets('a project tile starts a new session; its corner button continues the last', (tester) async {
    session.widgets.claude.value = projects(2);
    await show(tester);
    await tester.tap(find.text('Project 2'));
    await tester.pump();
    await tester.tap(find.byTooltip('Continue the last chat in Project 1'));
    await tester.pump();
    expect([for (final s in session.sent.whereType<ClaudeStart>()) (s.id, s.resume)], [('p2', false), ('p1', true)]);
  });

  testWidgets('switching an account asks first', (tester) async {
    session.widgets.ai.value = accounts;
    session.widgets.claude.value = projects(1);
    await show(tester);
    expect(find.text('5h 39% · week 13%'), findsOneWidget);
    await tester.tap(find.text('alex'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(session.sent.whereType<ClaudeSwitch>(), isEmpty);
    await tester.tap(find.text('alex'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Switch'));
    await tester.pumpAndSettle();
    expect(session.sent.whereType<ClaudeSwitch>().single.number, 2);
  });

  testWidgets('tapping the active account does nothing', (tester) async {
    session.widgets.ai.value = accounts;
    await show(tester);
    await tester.tap(find.text('sam'));
    await tester.pumpAndSettle();
    expect(find.text('Switch'), findsNothing);
  });

  testWidgets("shows what the laptop turned down", (tester) async {
    session.widgets.claude.value = projects(1);
    await show(tester);
    session.widgets.take(const ErrorMsg('Windows Terminal isn’t installed.'));
    await tester.pump();
    expect(find.text('Windows Terminal isn’t installed.'), findsOneWidget);
  });

  testWidgets('ten projects and four accounts fit a phone on its side', (tester) async {
    session.widgets.ai.value = AiLimits(available: true, accounts: [for (var i = 1; i <= 4; i++) AiAccount(number: i, name: 'a-rather-long-account-name-$i', active: i == 1)]);
    session.widgets.claude.value = ClaudeState([for (var i = 1; i <= 10; i++) ClaudeProject(id: 'p$i', name: 'A project with a very long folder name $i')]);
    await show(tester);
    expect(tester.takeException(), isNull);
    expect(tester.getRect(find.text('A project with a very long folder name 10')).bottom, lessThanOrEqualTo(phoneLandscape.height));
  });

  testWidgets('no projects says where to add them', (tester) async {
    session.widgets.claude.value = const ClaudeState([]);
    await show(tester);
    expect(find.textContaining('ClaudeProjects'), findsOneWidget);
  });

  test('the page can be saved in a layout', () {
    final layout = Layout([DeckPage(id: 'c', kind: PageKind.claude, title: 'Claude Code')]);
    expect(Layout.fromJson(layout.toJson()).pages.single.kind, PageKind.claude);
  });
}
