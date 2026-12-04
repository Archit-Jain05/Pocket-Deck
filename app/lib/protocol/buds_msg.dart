part of 'msg.dart';

// The Buds page.

/// Start or stop `buds_state` messages.
class BudsSub extends Msg {
  const BudsSub(this.on);
  final bool on;
  @override
  String get t => 'buds_sub';
  @override
  Map<String, Object?> get fields => {'on': on};
}

/// The Galaxy Buds connected to the laptop. Null numbers: not reported.
/// Places are 'ear', 'out' or 'case'.
class BudsState extends Msg {
  const BudsState({this.name, this.connected = false, this.left, this.right, this.caseLevel, this.leftPlace, this.rightPlace});
  final String? name, leftPlace, rightPlace;
  final bool connected;
  final int? left, right, caseLevel;

  factory BudsState.fromJson(Map<String, Object?> j) => BudsState(
    name: j['name'] as String?,
    connected: j['connected'] as bool? ?? false,
    left: j['left'] as int?,
    right: j['right'] as int?,
    caseLevel: j['case'] as int?,
    leftPlace: j['leftPlace'] as String?,
    rightPlace: j['rightPlace'] as String?,
  );

  @override
  String get t => 'buds_state';
  @override
  Map<String, Object?> get fields => {'name': name, 'connected': connected, 'left': left, 'right': right, 'case': caseLevel, 'leftPlace': leftPlace, 'rightPlace': rightPlace};
}
