part of 'msg.dart';

// Workflows. See protocol/PROTOCOL.md.

class CommandsGet extends Msg {
  const CommandsGet();
  @override
  String get t => 'commands_get';
  @override
  Map<String, Object?> get fields => const {};
}

/// The commands defined on the laptop: ids and names only.
class Commands extends Msg {
  const Commands(this.items);
  final List<CommandItem> items;
  @override
  String get t => 'commands';
  @override
  Map<String, Object?> get fields => {'items': [for (final i in items) i.toJson()]};
}

class Workflow extends Msg {
  const Workflow(this.steps);
  final List<WorkflowStep> steps;
  @override
  String get t => 'workflow';
  @override
  Map<String, Object?> get fields => {'steps': [for (final s in steps) s.toJson()]};
}

class CommandItem {
  const CommandItem({required this.id, required this.name});
  final String id, name;

  factory CommandItem.fromJson(Map<String, Object?> j) => CommandItem(id: j['id'] as String, name: j['name'] as String);

  Map<String, Object?> toJson() => {'id': id, 'name': name};
}

/// [kind] is app, keys, media or command; [value] an app id, a key combo, a
/// media op or a command id. [snap] is for app steps only.
class WorkflowStep {
  const WorkflowStep(this.kind, this.value, {this.snap});
  final String kind, value;
  final String? snap;

  factory WorkflowStep.fromJson(Map<String, Object?> j) =>
      WorkflowStep(j['kind'] as String, j['value'] as String, snap: j['snap'] as String?);

  Map<String, Object?> toJson() => {'kind': kind, 'value': value, 'snap': ?snap};
}
