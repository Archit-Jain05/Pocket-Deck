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

/// [op] is touch ([value] 1 on, 0 off), noise ([value] 0 off, 1 noise cancelling, 2 ambient sound) or
/// equaliser (0 normal, 1 bass boost, 2 soft, 3 dynamic, 4 clear, 5 treble boost).
class BudsCmd extends Msg {
  const BudsCmd(this.op, this.value);
  final String op;
  final int value;
  @override
  String get t => 'buds_set';
  @override
  Map<String, Object?> get fields => {'op': op, 'value': value};
}

/// The Galaxy Buds connected to the laptop. Null numbers: not reported.
/// Places are 'ear', 'out' or 'case'.
class BudsState extends Msg {
  const BudsState({this.name, this.connected = false, this.left, this.right, this.caseLevel, this.leftPlace, this.rightPlace, this.busy = false, this.equaliser});
  final String? name, leftPlace, rightPlace;
  final bool connected, busy;
  final int? left, right, caseLevel, equaliser;

  factory BudsState.fromJson(Map<String, Object?> j) => BudsState(
    name: j['name'] as String?,
    connected: j['connected'] as bool? ?? false,
    left: j['left'] as int?,
    right: j['right'] as int?,
    caseLevel: j['case'] as int?,
    leftPlace: j['leftPlace'] as String?,
    rightPlace: j['rightPlace'] as String?,
    busy: j['busy'] as bool? ?? false,
    equaliser: j['equaliser'] as int?,
  );

  @override
  String get t => 'buds_state';
  @override
  Map<String, Object?> get fields => {
    'name': name,
    'connected': connected,
    'left': left,
    'right': right,
    'case': caseLevel,
    'leftPlace': leftPlace,
    'rightPlace': rightPlace,
    'busy': busy,
    'equaliser': equaliser,
  };
}
