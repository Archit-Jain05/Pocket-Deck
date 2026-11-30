part of 'msg.dart';

// The System controls page.

/// Start or stop `system_state` messages.
class SystemSub extends Msg {
  const SystemSub(this.on);
  final bool on;
  @override
  String get t => 'system_sub';
  @override
  Map<String, Object?> get fields => {'on': on};
}

/// [op] is wifi, bluetooth or mic_mute ([value] 0 or 1), brightness (0..100)
/// or power_mode (0 best efficiency, 1 balanced, 2 best performance).
class SystemCmd extends Msg {
  const SystemCmd(this.op, this.value);
  final String op;
  final int value;
  @override
  String get t => 'system_set';
  @override
  Map<String, Object?> get fields => {'op': op, 'value': value};
}

/// The laptop's quick settings. Null: the laptop can't offer that control.
class SystemState extends Msg {
  const SystemState({this.wifi, this.network, this.bluetooth, this.brightness, this.micMuted, this.powerMode, this.batterySaver});
  final bool? wifi, bluetooth, micMuted, batterySaver;
  final String? network;
  final int? brightness, powerMode;

  factory SystemState.fromJson(Map<String, Object?> j) => SystemState(
        wifi: j['wifi'] as bool?,
        network: j['network'] as String?,
        bluetooth: j['bluetooth'] as bool?,
        brightness: j['brightness'] as int?,
        micMuted: j['micMuted'] as bool?,
        powerMode: j['powerMode'] as int?,
        batterySaver: j['batterySaver'] as bool?,
      );

  @override
  String get t => 'system_state';
  @override
  Map<String, Object?> get fields => {
        'wifi': wifi,
        'network': network,
        'bluetooth': bluetooth,
        'brightness': brightness,
        'micMuted': micMuted,
        'powerMode': powerMode,
        'batterySaver': batterySaver,
      };
}
