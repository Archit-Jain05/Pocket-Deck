// The desktop widget pages: AI usage limits, device batteries and To Do.
part of 'msg.dart';

final _widgetTypes = <String, Msg Function(Map<String, Object?>)>{
  'widget_sub': (j) => WidgetSub(j['widget'] as String, j['on'] as bool),
  'todo_tick': (j) => TodoTick(j['id'] as String, j['done'] as bool),
  'ai_limits': (j) => AiLimits(available: j['available'] as bool, accounts: _list(j['accounts'], AiAccount.fromJson)),
  'batteries': (j) => Batteries(pulse: j['pulse'] as bool, items: _list(j['items'], DeviceBattery.fromJson)),
  'claude': (j) => ClaudeState(_list(j['sessions'], ClaudeSession.fromJson)),
  'claude_start': (j) => ClaudeStart(j['id'] as String, resume: j['resume'] as bool),
  'claude_switch': (j) => ClaudeSwitch(j['number'] as int),
  'todo': (j) => TodoState(
        pulse: j['pulse'] as bool,
        lists: _list(j['lists'], TodoList.fromJson),
        tasks: _list(j['tasks'], TodoTask.fromJson),
        pending: j['pending'] as int,
        synced: j['synced'] as int?,
      ),
};

List<T> _list<T>(Object? v, T Function(Map<String, Object?>) item) => [for (final i in v as List) item(i as Map<String, Object?>)];

// Phone → laptop

/// Open Claude Code on the laptop: [resume] reopens the listed session,
/// otherwise a new one starts in its folder.
class ClaudeStart extends Msg {
  const ClaudeStart(this.id, {this.resume = false});
  final String id;
  final bool resume;
  @override
  String get t => 'claude_start';
  @override
  Map<String, Object?> get fields => {'id': id, 'resume': resume};
}

/// Make the cswap account with this number the active one.
class ClaudeSwitch extends Msg {
  const ClaudeSwitch(this.number);
  final int number;
  @override
  String get t => 'claude_switch';
  @override
  Map<String, Object?> get fields => {'number': number};
}

class ClaudeState extends Msg {
  const ClaudeState(this.sessions);
  final List<ClaudeSession> sessions;
  @override
  String get t => 'claude';
  @override
  Map<String, Object?> get fields => {'sessions': [for (final s in sessions) s.toJson()]};
}

class ClaudeSession {
  const ClaudeSession({required this.id, required this.name});
  final String id, name;
  factory ClaudeSession.fromJson(Map<String, Object?> j) => ClaudeSession(id: j['id'] as String, name: j['name'] as String);
  Map<String, Object?> toJson() => {'id': id, 'name': name};
}

/// [widget] is ai, batteries, todo or claude; [on] while the phone is showing that page.
class WidgetSub extends Msg {
  const WidgetSub(this.widget, this.on);
  final String widget;
  final bool on;
  @override
  String get t => 'widget_sub';
  @override
  Map<String, Object?> get fields => {'widget': widget, 'on': on};
}

/// Tick a listed task off ([done]) or reopen a completed one.
class TodoTick extends Msg {
  const TodoTick(this.id, this.done);
  final String id;
  final bool done;
  @override
  String get t => 'todo_tick';
  @override
  Map<String, Object?> get fields => {'id': id, 'done': done};
}

// Laptop → phone

class AiLimits extends Msg {
  const AiLimits({required this.available, required this.accounts});
  final bool available;
  final List<AiAccount> accounts;
  @override
  String get t => 'ai_limits';
  @override
  Map<String, Object?> get fields => {'available': available, 'accounts': [for (final a in accounts) a.toJson()]};
}

class AiAccount {
  const AiAccount({required this.name, required this.active, this.fiveHour, this.week, this.number = 0});
  final String name;
  final bool active;
  final AiWindow? fiveHour, week;
  final int number; // cswap's

  factory AiAccount.fromJson(Map<String, Object?> j) => AiAccount(
        name: j['name'] as String,
        active: j['active'] as bool,
        fiveHour: AiWindow.fromJson(j['fiveHour']),
        week: AiWindow.fromJson(j['week']),
        number: j['number'] as int? ?? 0,
      );

  Map<String, Object?> toJson() => {'name': name, 'active': active, 'fiveHour': fiveHour?.toJson(), 'week': week?.toJson(), 'number': number};
}

/// A usage window: percent used, and when it resets (Unix seconds).
class AiWindow {
  const AiWindow({required this.pct, this.resetsAt});
  final double pct;
  final int? resetsAt;

  static AiWindow? fromJson(Object? j) => j == null ? null : AiWindow(pct: _d((j as Map)['pct']), resetsAt: j['resetsAt'] as int?);

  Map<String, Object?> toJson() => {'pct': pct, 'resetsAt': resetsAt};
}

class Batteries extends Msg {
  const Batteries({required this.pulse, required this.items});

  /// False: the laptop has no device batteries to give (Pulse isn't running).
  final bool pulse;
  final List<DeviceBattery> items;
  @override
  String get t => 'batteries';
  @override
  Map<String, Object?> get fields => {'pulse': pulse, 'items': [for (final i in items) i.toJson()]};
}

class DeviceBattery {
  const DeviceBattery({required this.name, this.level, required this.kind, required this.charging});
  final String name, kind;
  final int? level;
  final bool charging;

  factory DeviceBattery.fromJson(Map<String, Object?> j) =>
      DeviceBattery(name: j['name'] as String, level: j['level'] as int?, kind: j['kind'] as String, charging: j['charging'] as bool);

  Map<String, Object?> toJson() => {'name': name, 'level': level, 'kind': kind, 'charging': charging};
}

/// The `todo` message.
class TodoState extends Msg {
  const TodoState({required this.pulse, required this.lists, required this.tasks, required this.pending, this.synced});
  final bool pulse;
  final List<TodoList> lists;
  final List<TodoTask> tasks;
  final int pending;
  final int? synced;
  @override
  String get t => 'todo';
  @override
  Map<String, Object?> get fields => {
        'pulse': pulse,
        'lists': [for (final l in lists) l.toJson()],
        'tasks': [for (final x in tasks) x.toJson()],
        'pending': pending,
        'synced': synced,
      };
}

class TodoList {
  const TodoList({required this.id, required this.name, required this.isDefault});
  final String id, name;
  final bool isDefault;

  factory TodoList.fromJson(Map<String, Object?> j) =>
      TodoList(id: j['id'] as String, name: j['name'] as String, isDefault: j['isDefault'] as bool);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'isDefault': isDefault};
}

class TodoTask {
  const TodoTask({this.id, required this.list, required this.title, this.due, required this.important, required this.repeating, required this.done});

  /// Null while the task can't be ticked yet (waiting to be saved).
  final String? id;
  final String list, title;
  final String? due; // yyyy-MM-dd
  final bool important, repeating, done;

  factory TodoTask.fromJson(Map<String, Object?> j) => TodoTask(
        id: j['id'] as String?,
        list: j['list'] as String,
        title: j['title'] as String,
        due: j['due'] as String?,
        important: j['important'] as bool,
        repeating: j['repeating'] as bool,
        done: j['done'] as bool,
      );

  Map<String, Object?> toJson() =>
      {'id': id, 'list': list, 'title': title, 'due': due, 'important': important, 'repeating': repeating, 'done': done};
}
