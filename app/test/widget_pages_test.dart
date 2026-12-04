import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/edit/edit_pages.dart';
import 'package:pocketdeck/layout.dart';
import 'package:pocketdeck/look/look.dart';
import 'package:pocketdeck/pages/ai_limits_page.dart';
import 'package:pocketdeck/pages/batteries_page.dart';
import 'package:pocketdeck/pages/deck_view.dart';
import 'package:pocketdeck/pages/todo_page.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'fake_session.dart';

void main() {
  late FakeSession session;
  setUp(() => session = FakeSession()..state.value = LinkState.connected);

  List<(String, bool)> subs() => [for (final m in session.sent.whereType<WidgetSub>()) (m.widget, m.on)];

  /// Counts the vibrations asked of Android.
  List<String> listenForBuzz(WidgetTester tester) {
    final buzzes = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), (call) async {
      buzzes.add(call.method);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('deck/buzz'), null));
    return buzzes;
  }

  Layout deck(List<PageKind> kinds) => Layout([for (final (i, k) in kinds.indexed) DeckPage(id: 'p$i', kind: k, title: 'Page $i')]);

  group('switching accounts', () {
    const limits = AiLimits(available: true, accounts: [
      AiAccount(number: 1, name: 'sam', active: true),
      AiAccount(number: 2, name: 'alex', active: false),
    ]);

    Future<void> show(WidgetTester tester) async {
      useLandscapePhone(tester);
      session.widgets.ai.value = limits;
      await tester.pumpWidget(host(AiLimitsPage(session: session)));
    }

    testWidgets('a tap on another account asks first', (tester) async {
      await show(tester);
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
      await show(tester);
      await tester.tap(find.text('sam'));
      await tester.pumpAndSettle();
      expect(find.text('Switch'), findsNothing);
    });

    testWidgets('shows what the laptop turned down', (tester) async {
      await show(tester);
      session.widgets.take(const ErrorMsg('cswap couldn’t switch accounts.'));
      await tester.pump();
      expect(find.text('cswap couldn’t switch accounts.'), findsOneWidget);
    });
  });

  group('asking the laptop', () {
    testWidgets('only while the page is showing', (tester) async {
      await tester.pumpWidget(host(DeckView(session: session, layout: deck([PageKind.windows, PageKind.batteries, PageKind.windows]))));
      expect(subs(), isEmpty);
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
      await tester.pumpAndSettle();
      expect(subs(), [('batteries', true)]);
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
      await tester.pumpAndSettle();
      expect(subs(), [('batteries', true), ('batteries', false)]);
    });

    testWidgets('two pages of a kind side by side stay subscribed', (tester) async {
      await tester.pumpWidget(host(DeckView(session: session, layout: deck([PageKind.todo, PageKind.todo]))));
      await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
      await tester.pumpAndSettle();
      expect(subs(), [('todo', true)]);
    });

    testWidgets('again after a reconnect', (tester) async {
      await tester.pumpWidget(host(AiLimitsPage(session: session)));
      session.state.value = LinkState.reconnecting;
      session.state.value = LinkState.connected;
      expect(subs(), [('ai', true), ('ai', true)]);
    });

    testWidgets('not while the app is in the background', (tester) async {
      await tester.pumpWidget(host(BatteriesPage(session: session)));
      for (final s in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      for (final s in [AppLifecycleState.hidden, AppLifecycleState.inactive, AppLifecycleState.resumed]) {
        tester.binding.handleAppLifecycleStateChanged(s);
      }
      expect(subs(), [('batteries', true), ('batteries', false), ('batteries', true)]);
    });
  });

  test('the session keeps what the laptop says about the widgets', () {
    session.widgets.take(const Batteries(pulse: true, items: []));
    session.widgets.take(const AiLimits(available: true, accounts: []));
    session.widgets.take(const TodoState(pulse: false, lists: [], tasks: [], pending: 0));
    expect(session.widgets.batteries.value!.pulse, isTrue);
    expect(session.widgets.ai.value!.available, isTrue);
    expect(session.widgets.todo.value!.pulse, isFalse);
  });

  group('AI limits', () {
    final now = DateTime(2026, 12, 1, 12);
    int at(Duration d) => now.add(d).millisecondsSinceEpoch ~/ 1000;
    Widget page() => host(AiLimitsPage(session: session, now: () => now));
    AiAccount account(String name, {bool active = false}) => AiAccount(
          name: name,
          active: active,
          fiveHour: AiWindow(pct: 39.4, resetsAt: at(const Duration(hours: 4, minutes: 9))),
          week: AiWindow(pct: 93, resetsAt: at(const Duration(days: 2, hours: 3))),
        );

    testWidgets('shows each account, its figures and when they reset', (tester) async {
      session.widgets.ai.value = AiLimits(available: true, accounts: [account('sam', active: true)]);
      await tester.pumpWidget(page());
      expect(find.text('sam'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Active account')), findsOneWidget);
      expect(find.text('39%'), findsOneWidget);
      expect(find.text('93%'), findsOneWidget);
      expect(find.text('4h 9m · 16:09'), findsOneWidget);
      expect(find.text('2d 3h · Thu 15:00'), findsOneWidget);
    });

    testWidgets('a window past its reset counts as 0%, an unreadable one as a dash', (tester) async {
      session.widgets.ai.value = AiLimits(available: true, accounts: [
        AiAccount(name: 'sam', active: false, fiveHour: AiWindow(pct: 80, resetsAt: at(const Duration(minutes: -1))), week: null),
      ]);
      await tester.pumpWidget(page());
      expect(find.text('0%'), findsOneWidget);
      expect(find.text('80%'), findsNothing);
      expect(find.text('—'), findsWidgets);
    });

    testWidgets('says when it is waiting, and when cswap is not there', (tester) async {
      await tester.pumpWidget(page());
      expect(find.text('Waiting for the laptop…'), findsOneWidget);
      session.widgets.ai.value = const AiLimits(available: false, accounts: []);
      await tester.pump();
      expect(find.textContaining('cswap'), findsOneWidget);
    });

    testWidgets('four accounts fit a phone on its side, with no scrolling', (tester) async {
      useLandscapePhone(tester);
      session.widgets.ai.value = AiLimits(available: true, accounts: [for (var i = 0; i < 4; i++) account('a.rather.long.account.name.$i', active: i == 0)]);
      await tester.pumpWidget(host(DeckView(session: session, layout: deck([PageKind.aiLimits]))));
      expect(tester.takeException(), isNull);
      expect(find.descendant(of: find.byType(AiLimitsPage), matching: find.byType(Scrollable)), findsNothing);
      expect(tester.getRect(find.text('a.rather.long.account.name.3')).bottom, lessThanOrEqualTo(phoneLandscape.height));
    });
  });

  group('batteries', () {
    testWidgets('shows each device, charging or not', (tester) async {
      session.widgets.batteries.value = const Batteries(pulse: true, items: [
        DeviceBattery(name: 'This laptop', level: 80, kind: 'laptop', charging: true),
        DeviceBattery(name: 'Buds', level: 9, kind: 'earbuds', charging: false),
        DeviceBattery(name: 'Odd', level: null, kind: 'toaster', charging: false),
      ]);
      await tester.pumpWidget(host(BatteriesPage(session: session)));
      expect(find.text('80%'), findsOneWidget);
      expect(find.text('9%'), findsOneWidget);
      expect(find.text('Buds'), findsOneWidget);
      expect(find.text('—'), findsOneWidget);
      expect(find.bySemanticsLabel('Charging'), findsOneWidget);
      expect(find.textContaining('Pulse'), findsNothing);
    });

    testWidgets('the rings are green, amber when low and red when very low, as on the desktop', (tester) async {
      session.widgets.batteries.value = const Batteries(pulse: true, items: [
        DeviceBattery(name: 'Fine', level: 80, kind: 'laptop', charging: false),
        DeviceBattery(name: 'Low', level: 15, kind: 'phone', charging: false),
        DeviceBattery(name: 'Empty', level: 5, kind: 'earbuds', charging: false),
        DeviceBattery(name: 'Charging', level: 5, kind: 'mouse', charging: true),
      ]);
      await tester.pumpWidget(host(BatteriesPage(session: session)));
      final colours = [for (final r in tester.widgetList<CircularProgressIndicator>(find.byType(CircularProgressIndicator))) r.color];
      expect(colours, [C.good, C.watch, C.error, C.good]);
    });

    testWidgets('without Pulse it says so and still shows the laptop', (tester) async {
      session.widgets.batteries.value = const Batteries(pulse: false, items: [DeviceBattery(name: 'This laptop', level: 80, kind: 'laptop', charging: false)]);
      await tester.pumpWidget(host(BatteriesPage(session: session)));
      expect(find.textContaining('Pulse'), findsOneWidget);
      expect(find.text('80%'), findsOneWidget);
    });

    for (final n in [1, 5, 8]) {
      testWidgets('$n devices fit a phone on its side, with no scrolling', (tester) async {
        useLandscapePhone(tester);
        session.widgets.batteries.value = Batteries(pulse: false, items: [
          for (var i = 0; i < n; i++) DeviceBattery(name: 'A device with a very long name $i', level: 100, kind: 'phone', charging: true),
        ]);
        await tester.pumpWidget(host(DeckView(session: session, layout: deck([PageKind.batteries]))));
        expect(tester.takeException(), isNull);
        expect(find.descendant(of: find.byType(BatteriesPage), matching: find.byType(Scrollable)), findsNothing);
      });
    }
  });

  group('To Do', () {
    final now = DateTime(2026, 12, 1, 12);
    TodoTask task(String title, {String? id, String list = 'L1', String? due, bool important = false, bool repeating = false, bool done = false}) =>
        TodoTask(id: id, list: list, title: title, due: due, important: important, repeating: repeating, done: done);
    TodoState state(List<TodoTask> tasks, {int pending = 0}) => TodoState(
        pulse: true,
        lists: const [TodoList(id: 'L2', name: 'Shop', isDefault: false), TodoList(id: 'L1', name: 'Tasks', isDefault: true)],
        tasks: tasks,
        pending: pending);
    Widget page() => host(TodoPage(session: session, now: () => now));

    testWidgets("shows the default list's tasks, and another list's on a tap", (tester) async {
      final buzzes = listenForBuzz(tester);
      session.widgets.todo.value = state([task('Water plants', id: 'a', due: '2026-12-01'), task('Milk', id: 'b', list: 'L2')]);
      await tester.pumpWidget(page());
      expect(find.text('Water plants'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Milk'), findsNothing);
      await tester.tap(find.text('Shop'));
      await tester.pump();
      expect(find.text('Milk'), findsOneWidget);
      expect(find.text('Water plants'), findsNothing);
      expect(buzzes, ['click']);
    });

    testWidgets('due dates read like the widget', (tester) async {
      session.widgets.todo.value = state([
        task('a', id: 'a', due: '2026-11-28'),
        task('b', id: 'b', due: '2026-12-02'),
        task('c', id: 'c', due: '2026-12-05'),
        task('d', id: 'd', due: '2026-12-20'),
      ]);
      await tester.pumpWidget(page());
      Color? colorOf(String text) => tester.widget<Text>(find.text(text)).style?.color;
      expect(colorOf('28 Nov'), C.error);
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.text('Sat'), findsOneWidget);
      expect(find.text('20 Dec'), findsOneWidget);
    });

    testWidgets('the circle ticks a task off, and reopens a completed one', (tester) async {
      final buzzes = listenForBuzz(tester);
      session.widgets.todo.value = state([task('Open one', id: 'a'), task('Done one', id: 'z', done: true)]);
      await tester.pumpWidget(page());
      expect(find.text('1 completed'), findsOneWidget);
      expect(tester.widget<Text>(find.text('Done one')).style?.decoration, TextDecoration.lineThrough);
      await tester.tap(find.byTooltip('Tick off Open one'));
      await tester.tap(find.byTooltip('Reopen Done one'));
      expect([for (final m in session.sent.whereType<TodoTick>()) (m.id, m.done)], [('a', true), ('z', false)]);
      expect(buzzes, ['click', 'click']);
    });

    testWidgets('a repeating task is left for the laptop', (tester) async {
      session.widgets.todo.value = state([task('Weekly', id: 'a', repeating: true)]);
      await tester.pumpWidget(page());
      await tester.tap(find.byTooltip('Tick off Weekly'));
      await tester.pump();
      expect(session.sent.whereType<TodoTick>(), isEmpty);
      expect(find.text('Repeating tasks can only be ticked off in To Do on the laptop.'), findsOneWidget);
    });

    testWidgets("a task that isn't saved yet can't be ticked", (tester) async {
      session.widgets.todo.value = state([task('Fresh')], pending: 1);
      await tester.pumpWidget(page());
      await tester.tap(find.byTooltip('Waiting to be saved: Fresh'), warnIfMissed: false);
      expect(session.sent.whereType<TodoTick>(), isEmpty);
      expect(find.text('1 to save'), findsOneWidget);
    });

    testWidgets('there is no adding or deleting', (tester) async {
      session.widgets.todo.value = state([task('Water plants', id: 'a')]);
      await tester.pumpWidget(page());
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(IconButton), findsOneWidget); // the circle
    });

    testWidgets('what the laptop turns down is shown', (tester) async {
      await tester.pumpWidget(page());
      session.widgets.take(const ErrorMsg("Couldn't save that in To Do."));
      await tester.pump();
      expect(find.text("Couldn't save that in To Do."), findsOneWidget);
    });

    testWidgets('says when it is waiting, without Pulse, and when a list is empty', (tester) async {
      await tester.pumpWidget(page());
      expect(find.text('Waiting for the laptop…'), findsOneWidget);
      session.widgets.todo.value = const TodoState(pulse: false, lists: [], tasks: [], pending: 0);
      await tester.pump();
      expect(find.textContaining('Pulse'), findsOneWidget);
      session.widgets.todo.value = state([]);
      await tester.pump();
      expect(find.text('Nothing to do'), findsOneWidget);
    });

    testWidgets('many long tasks fit a phone on its side and scroll', (tester) async {
      useLandscapePhone(tester);
      session.widgets.todo.value = state([
        for (var i = 0; i < 40; i++) task('A task with a title long enough to need cutting off somewhere along the row $i ' * 2, id: '$i', due: '2026-11-01', important: true, repeating: true),
      ], pending: 12);
      await tester.pumpWidget(host(DeckView(session: session, layout: deck([PageKind.todo]))));
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('the three pages can be added', (tester) async {
    Layout? result;
    await tester.pumpWidget(MaterialApp(home: Builder(builder: (context) => TextButton(
          onPressed: () async => result = await editPages(context, Layout([])),
          child: const Text('go'),
        ))));
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    for (final name in ['AI limits', 'Batteries', 'To Do']) {
      await tester.tap(find.text('Add page'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.widgetWithText(ListTile, name).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, name).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(result!.pages.map((p) => p.kind), [PageKind.aiLimits, PageKind.batteries, PageKind.todo]);
    expect(Layout.fromJson(result!.toJson()).pages.map((p) => p.kind), result!.pages.map((p) => p.kind));
  });
}
