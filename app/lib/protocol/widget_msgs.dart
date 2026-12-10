// The desktop widget pages: AI usage limits, device batteries and To Do.
part of 'msg.dart';

final _widgetTypes = <String, Msg Function(Map<String, Object?>)>{
  'widget_sub': (j) => WidgetSub(j['widget'] as String, j['on'] as bool),
  'todo_tick': (j) => TodoTick(j['id'] as String, j['done'] as bool),
  'ai_limits': (j) => AiLimits(available: j['available'] as bool, accounts: _list(j['accounts'], AiAccount.fromJson)),
  'batteries': (j) => Batteries(pulse: j['pulse'] as bool, items: _list(j['items'], DeviceBattery.fromJson)),
  'claude': (j) => ClaudeState(_list(j['sessions'], ClaudeSession.fromJson)),
  'claude_start': (j) => ClaudeStart(j['id'] as String, resume: j['resume'] as bool),
  'claude_close': (j) => ClaudeClose(j['id'] as String),
  'claude_delete': (j) => ClaudeDelete(j['id'] as String),
  'claude_switch': (j) => ClaudeSwitch(j['number'] as int),
  'github': (j) => GitHubState(
        available: j['available'] as bool,
        login: j['login'] as String,
        total: j['total'] as int,
        followers: j['followers'] as int,
        repoCount: j['repoCount'] as int,
        from: j['from'] as String,
        weeks: (j['weeks'] as List).cast<String>(),
        repos: _list(j['repos'], GitHubRepo.fromJson),
      ),
  'repo_open': (j) => RepoOpen(j['id'] as String),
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
  const ClaudeSession({required this.id, required this.name, this.open = false});
  final String id, name;

  /// Running in a terminal on the laptop now (a laptop that can tell says so).
  final bool open;
  factory ClaudeSession.fromJson(Map<String, Object?> j) => ClaudeSession(id: j['id'] as String, name: j['name'] as String, open: j['open'] as bool? ?? false);
  Map<String, Object?> toJson() => {'id': id, 'name': name, if (open) 'open': true};
}

/// End a listed session that's open on the laptop; its conversation stays saved.
class ClaudeClose extends Msg {
  const ClaudeClose(this.id);
  final String id;
  @override
  String get t => 'claude_close';
  @override
  Map<String, Object?> get fields => {'id': id};
}

/// Delete a listed session; the laptop sends its conversation to the Recycle Bin.
class ClaudeDelete extends Msg {
  const ClaudeDelete(this.id);
  final String id;
  @override
  String get t => 'claude_delete';
  @override
  Map<String, Object?> get fields => {'id': id};
}

/// Open a listed repository's page in the laptop's browser.
class RepoOpen extends Msg {
  const RepoOpen(this.id);
  final String id;
  @override
  String get t => 'repo_open';
  @override
  Map<String, Object?> get fields => {'id': id};
}

/// A year of contributions and the repositories. [weeks] are seven characters,
/// Sunday first: the day's level 0..4, or '.' for none.
class GitHubState extends Msg {
  const GitHubState({required this.available, required this.login, required this.total, required this.followers, required this.repoCount, required this.from, required this.weeks, required this.repos});
  final bool available;
  final String login, from;
  final int total, followers, repoCount;
  final List<String> weeks;
  final List<GitHubRepo> repos;
  @override
  String get t => 'github';
  @override
  Map<String, Object?> get fields => {'available': available, 'login': login, 'total': total, 'followers': followers, 'repoCount': repoCount, 'from': from, 'weeks': weeks, 'repos': [for (final r in repos) r.toJson()]};
}

class GitHubRepo {
  const GitHubRepo({required this.id, required this.name, required this.private, required this.stars, this.language, this.color, this.pushedAt});
  final String id, name;
  final bool private;
  final int stars;
  final String? language, color;
  final int? pushedAt; // Unix seconds
  factory GitHubRepo.fromJson(Map<String, Object?> j) => GitHubRepo(
        id: j['id'] as String,
        name: j['name'] as String,
        private: j['private'] as bool,
        stars: j['stars'] as int,
        language: j['language'] as String?,
        color: j['color'] as String?,
        pushedAt: j['pushedAt'] as int?,
      );
  Map<String, Object?> toJson() => {'id': id, 'name': name, 'private': private, 'stars': stars, 'language': language, 'color': color, 'pushedAt': pushedAt};
}

/// [widget] is ai, batteries, todo, claude or github; [on] while the phone is showing that page.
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
