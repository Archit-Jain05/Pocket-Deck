import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:pocketdeck/edit/workflow_editor.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/pages/tile.dart';
import 'package:pocketdeck/pages/workflows_page.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';
import 'session_test.dart' show FakeLink, settle;

const morning = WorkflowTile('Morning', [
  SavedStep(WorkflowStep('app', 'a1', snap: 'left'), 'Code'),
  SavedStep(WorkflowStep('keys', 'win+d'), 'Desktop'),
  SavedStep(WorkflowStep('command', 'c1'), 'Dev server'),
]);

void main() {
  late FakeSession session;
  late DeckPage page;
  late int saves;

  setUp(() {
    session = FakeSession();
    session.apps.value = const [AppItem(id: 'a1', name: 'Code', icon: 'i1')];
    session.commands.value = const [CommandItem(id: 'c1', name: 'Dev server')];
    page = DeckPage(id: 'w', kind: PageKind.workflows, title: 'Workflows');
    saves = 0;
  });

  Future<void> show(WidgetTester tester) async {
    useLandscapePhone(tester);
    await tester.pumpWidget(host(WorkflowsPage(session: session, page: page, onChanged: (_) => saves++)));
  }

  Future<void> tapAndSettle(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  test('a workflow survives saving', () {
    page.tiles = [const EmptyTile(), morning];
    final json = jsonDecode(jsonEncode(Layout([page]).toJson())) as Map<String, Object?>;
    final again = Layout.fromJson(json);
    expect(again.toJson(), Layout([page]).toJson());
    expect((again.pages.single.tiles[1] as WorkflowTile).steps.first.step.snap, 'left');
  });

  test('the session keeps the laptop’s commands', () async {
    final link = FakeLink();
    final s = Session(open: () async => link, store: Store(File('${Directory.systemTemp.path}/pocketdeck-wf.json')));
    s.start();
    await settle();
    link.receive(const Commands([CommandItem(id: 'c1', name: 'Dev server')]));
    await settle();
    expect(s.commands.value.single.name, 'Dev server');
    s.stop();
  });

  testWidgets('opening the page asks for the commands', (tester) async {
    await show(tester);
    expect(session.sent.whereType<CommandsGet>(), hasLength(1));
  });

  testWidgets('an empty page is ten dotted placeholders', (tester) async {
    await show(tester);
    expect(find.byType(EmptyCell), findsNWidgets(10));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a tap sends the steps: ids, combos and ops only, no names', (tester) async {
    page.tiles = [morning];
    await show(tester);
    session.sent.clear();
    await tester.tap(find.text('Morning'));
    expect(session.sent.single.encode(),
        '{"t":"workflow","steps":[{"kind":"app","value":"a1","snap":"left"},{"kind":"keys","value":"win+d"},{"kind":"command","value":"c1"}]}');
  });

  testWidgets('building a workflow in an empty spot', (tester) async {
    await show(tester);
    await tester.tap(find.byType(EmptyCell).at(2));
    await tester.pumpAndSettle();
    expect(tester.widget<TextButton>(find.widgetWithText(TextButton, 'Save')).onPressed, isNull); // no steps yet
    await tester.enterText(find.byType(TextField), 'Work');

    await tapAndSettle(tester, find.text('App'));
    await tapAndSettle(tester, find.text('Code'));
    await tapAndSettle(tester, find.byType(DropdownButton<String>));
    await tapAndSettle(tester, find.text('Right half').last);

    await tapAndSettle(tester, find.text('Keys or media'));
    expect(find.text('Volume slider'), findsNothing); // not a step
    await tapAndSettle(tester, find.text('Play / pause'));

    await tapAndSettle(tester, find.text('Command'));
    await tapAndSettle(tester, find.text('Dev server'));

    await tapAndSettle(tester, find.text('Save'));
    expect(page.tiles.take(2), everyElement(isA<EmptyTile>()));
    final made = page.tiles[2] as WorkflowTile;
    expect(made.name, 'Work');
    expect(made.steps.map((s) => (s.step.kind, s.step.value, s.step.snap, s.label)), [
      ('app', 'a1', 'right', 'Code'),
      ('media', 'playpause', null, 'Play / pause'),
      ('command', 'c1', null, 'Dev server'),
    ]);
    expect(saves, 1);
  });

  testWidgets('with no commands on the laptop, the editor says where to add them', (tester) async {
    session.commands.value = const [];
    await show(tester);
    await tester.tap(find.byType(EmptyCell).first);
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Command'));
    expect(find.textContaining('settings.json'), findsOneWidget);
  });

  testWidgets('long-press edits: a step can be removed, and an unnamed workflow takes its first step’s name', (tester) async {
    page.tiles = [morning];
    await show(tester);
    await tester.longPress(find.text('Morning'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Edit'));
    await tester.enterText(find.byType(TextField), '');
    await tapAndSettle(tester, find.byTooltip('Remove Code'));
    await tapAndSettle(tester, find.text('Save'));
    final edited = page.tiles.single as WorkflowTile;
    expect(edited.name, 'Desktop');
    expect(edited.steps, hasLength(2));
  });

  testWidgets('leaving the editor changes nothing', (tester) async {
    page.tiles = [morning];
    await show(tester);
    await tester.longPress(find.text('Morning'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Edit'));
    await tapAndSettle(tester, find.byTooltip('Remove Code'));
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();
    expect((page.tiles.single as WorkflowTile).steps, hasLength(3));
    expect(saves, 0);
  });

  testWidgets('long-press removes a workflow; the ones after keep their spots', (tester) async {
    page.tiles = [morning, const WorkflowTile('Evening', [SavedStep(WorkflowStep('media', 'stop'), 'Stop')])];
    await show(tester);
    await tester.longPress(find.text('Morning'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Remove'));
    expect(page.tiles.first, isA<EmptyTile>());
    expect((page.tiles[1] as WorkflowTile).name, 'Evening');
    expect(saves, 1);
  });

  testWidgets('a full workflow takes no more steps', (tester) async {
    page.tiles = [WorkflowTile('Long', List.filled(maxSteps, const SavedStep(WorkflowStep('media', 'next'), 'Next')))];
    await show(tester);
    await tester.longPress(find.text('Long'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Edit'));
    expect(tester.widget<OutlinedButton>(find.ancestor(of: find.byIcon(LucideIcons.terminal), matching: find.bySubtype<OutlinedButton>())).onPressed, isNull);
  });

  testWidgets('a workflows page can be added from "Edit pages" and shows on the deck', (tester) async {
    useLandscapePhone(tester);
    final layout = Layout([DeckPage(id: 'p', kind: PageKind.pinned, title: 'Pinned')]);
    await tester.pumpWidget(host(DeckView(session: session, layout: layout)));
    await tester.tap(find.byKey(const ValueKey('page-title'))); // the page settings are in the page dial
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit pages'));
    await tester.pumpAndSettle();
    await tapAndSettle(tester, find.text('Add page'));
    await tapAndSettle(tester, find.text('Workflows'));
    await tapAndSettle(tester, find.text('Done'));
    // The deck also appends the media page, so the new one may be a swipe further on.
    for (var i = 0; i < 2 && find.byType(WorkflowsPage).evaluate().isEmpty; i++) {
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
      await tester.pumpAndSettle();
    }
    expect(find.byType(WorkflowsPage), findsOneWidget);
  });
}
