part of 'layout.dart';

/// One step of a workflow, with the name it reads as (kept so it reads well
/// while the laptop is away). The laptop is sent [step] only.
class SavedStep {
  const SavedStep(this.step, this.label);
  final WorkflowStep step;
  final String label;

  factory SavedStep.fromJson(Map<String, Object?> j) => SavedStep(WorkflowStep.fromJson(j), j['label'] as String? ?? '');

  Map<String, Object?> toJson() => {...step.toJson(), 'label': label};
}

/// A named list of steps that one tap runs.
class WorkflowTile extends Tile {
  const WorkflowTile(this.name, this.steps);
  final String name;
  final List<SavedStep> steps;

  factory WorkflowTile.fromJson(Map<String, Object?> j) =>
      WorkflowTile(j['name'] as String, [for (final s in j['steps'] as List) SavedStep.fromJson(s as Map<String, Object?>)]);

  @override
  Map<String, Object?> toJson() => {'kind': 'workflow', 'name': name, 'steps': [for (final s in steps) s.toJson()]};
}
