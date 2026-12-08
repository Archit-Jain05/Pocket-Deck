// Protocol v1 messages. See protocol/PROTOCOL.md.
import 'dart:convert';

part 'system_msg.dart';
part 'workflow_msg.dart';
part 'controls_msg.dart';
part 'buds_msg.dart';
part 'widget_msgs.dart';

sealed class Msg {
  const Msg();

  String get t;
  Map<String, Object?> get fields;

  String encode() => jsonEncode({'t': t, ...fields});

  /// Parses one line. Throws [FormatException] on bad JSON, an unknown `t`
  /// or a field of the wrong type.
  static Msg parse(String line) {
    final j = jsonDecode(line);
    if (j is! Map<String, Object?>) throw const FormatException('Message is not an object');
    try {
      return _fromJson(j);
    } on TypeError catch (e) {
      throw FormatException('Bad field in ${j['t']}: $e');
    }
  }

  static Msg _fromJson(Map<String, Object?> j) => switch (j['t']) {
        'hello' => Hello(v: j['v'] as int, device: j['device'] as String, token: j['token'] as String?),
        'pair' => Pair(code: j['code'] as String, device: j['device'] as String),
        'launch' => Launch(j['id'] as String),
        'window' => WindowCmd(hwnd: j['hwnd'] as int, op: j['op'] as String, tab: j['tab'] as int?),
        'keys' => Keys(j['combo'] as String),
        'media' => Media(j['op'] as String),
        'volume' => VolumeCmd(op: j['op'] as String, level: _dn(j['level'])),
        'icon_get' => IconGet(j['key'] as String),
        'apps_get' => const AppsGet(),
        'mouse' => MouseCmd(op: j['op'] as String, dx: j['dx'] as int? ?? 0, dy: j['dy'] as int? ?? 0),
        'stats_sub' => StatsSub(j['on'] as bool),
        'ping' => const Ping(),
        'stats_history' => StatsHistory([for (final i in j['items'] as List) _fromJson({...i as Map<String, Object?>, 't': 'stats'}) as Stats]),
        'pong' => const Pong(),
        'welcome' => Welcome(
            v: j['v'] as int,
            laptop: j['laptop'] as String,
            token: j['token'] as String,
            wifi: j['wifi'] == null ? null : WifiInfo.fromJson(j['wifi'] as Map<String, Object?>),
            bluetooth: (j['bluetooth'] as Map<String, Object?>?)?['id'] as String?,
          ),
        'denied' => Denied(j['reason'] as String),
        'windows' => Windows([for (final i in j['items'] as List) WinItem.fromJson(i as Map<String, Object?>)]),
        'apps' => Apps([for (final i in j['items'] as List) AppItem.fromJson(i as Map<String, Object?>)]),
        'icon' => IconMsg(key: j['key'] as String, png: j['png'] as String),
        'volume_state' => VolumeState(level: _d(j['level']), muted: j['muted'] as bool),
        'game' => Game(state: j['state'] as String, name: j['name'] as String, pid: j['pid'] as int),
        'stats' => Stats(
            cpu: _d(j['cpu']),
            gpu: _dn(j['gpu']),
            cpuTemp: _dn(j['cpuTemp']),
            gpuTemp: _dn(j['gpuTemp']),
            ramUsed: j['ramUsed'] as int,
            ramTotal: j['ramTotal'] as int,
            down: _d(j['down']),
            up: _d(j['up']),
            fps: _dn(j['fps']),
            fpsNote: j['fpsNote'] as String?,
          ),
        'system' => SystemStats.fromJson(j),
        'error' => ErrorMsg(j['message'] as String),
        'commands_get' => const CommandsGet(),
        'commands' => Commands([for (final i in j['items'] as List) CommandItem.fromJson(i as Map<String, Object?>)]),
        'workflow' => Workflow([for (final i in j['steps'] as List) WorkflowStep.fromJson(i as Map<String, Object?>)]),
        'system_sub' => SystemSub(j['on'] as bool),
        'system_set' => SystemCmd(j['op'] as String, j['value'] as int),
        'system_state' => SystemState.fromJson(j),
        'buds_sub' => BudsSub(j['on'] as bool),
        'buds_set' => BudsCmd(j['op'] as String, j['value'] as int),
        'buds_state' => BudsState.fromJson(j),
        'media_state' => MediaState.fromJson(j),
        'media_seek' => MediaSeek(_d(j['position'])),
        'media_like' => MediaLike(j['liked'] as bool),
        final String t when _widgetTypes.containsKey(t) => _widgetTypes[t]!(j),
        final t => throw FormatException('Unknown message type: $t'),
      };
}

double _d(Object? v) => (v as num).toDouble();
double? _dn(Object? v) => (v as num?)?.toDouble();

// Phone → laptop

class Hello extends Msg {
  const Hello({required this.v, required this.device, this.token});
  final int v;
  final String device;
  final String? token;
  @override
  String get t => 'hello';
  @override
  Map<String, Object?> get fields => {'v': v, 'device': device, 'token': token};
}

class Pair extends Msg {
  const Pair({required this.code, required this.device});
  final String code, device;
  @override
  String get t => 'pair';
  @override
  Map<String, Object?> get fields => {'code': code, 'device': device};
}

class Launch extends Msg {
  const Launch(this.id);
  final String id;
  @override
  String get t => 'launch';
  @override
  Map<String, Object?> get fields => {'id': id};
}

/// [op] is toggle, front, minimise or close.
class WindowCmd extends Msg {
  const WindowCmd({required this.hwnd, required this.op, this.tab});
  final int hwnd;
  final String op;
  final int? tab; // one of a terminal's tabs
  @override
  String get t => 'window';
  @override
  Map<String, Object?> get fields => {'hwnd': hwnd, 'op': op, 'tab': ?tab};
}

class Keys extends Msg {
  const Keys(this.combo);
  final String combo;
  @override
  String get t => 'keys';
  @override
  Map<String, Object?> get fields => {'combo': combo};
}

/// [op] is playpause, next, prev or stop.
class Media extends Msg {
  const Media(this.op);
  final String op;
  @override
  String get t => 'media';
  @override
  Map<String, Object?> get fields => {'op': op};
}

/// [op] is up, down, mute or set; [level] 0..1 only with set.
class VolumeCmd extends Msg {
  const VolumeCmd({required this.op, this.level});
  final String op;
  final double? level;
  @override
  String get t => 'volume';
  @override
  Map<String, Object?> get fields => {'op': op, 'level': level};
}

class IconGet extends Msg {
  const IconGet(this.key);
  final String key;
  @override
  String get t => 'icon_get';
  @override
  Map<String, Object?> get fields => {'key': key};
}

class AppsGet extends Msg {
  const AppsGet();
  @override
  String get t => 'apps_get';
  @override
  Map<String, Object?> get fields => const {};
}

/// Sent every few seconds; the laptop answers with [Pong]. Silence after that means the link died.
class Ping extends Msg {
  const Ping();
  @override
  String get t => 'ping';
  @override
  Map<String, Object?> get fields => const {};
}

class Pong extends Msg {
  const Pong();
  @override
  String get t => 'pong';
  @override
  Map<String, Object?> get fields => const {};
}

/// The last minute of stats, oldest first, sent when the phone subscribes.
class StatsHistory extends Msg {
  const StatsHistory(this.items);
  final List<Stats> items;
  @override
  String get t => 'stats_history';
  @override
  Map<String, Object?> get fields => {'items': [for (final s in items) s.fields]};
}

class StatsSub extends Msg {
  const StatsSub(this.on);
  final bool on;
  @override
  String get t => 'stats_sub';
  @override
  Map<String, Object?> get fields => {'on': on};
}

/// The trackpad. [op] is move, scroll, zoom, left, right, down or up.
class MouseCmd extends Msg {
  const MouseCmd({required this.op, this.dx = 0, this.dy = 0});
  final String op;
  final int dx, dy;
  @override
  String get t => 'mouse';
  @override
  Map<String, Object?> get fields => {'op': op, 'dx': dx, 'dy': dy};
}

// Laptop → phone

class Welcome extends Msg {
  const Welcome({required this.v, required this.laptop, required this.token, this.wifi, this.bluetooth});
  final int v;
  final String laptop, token;

  /// Where a laptop that listens on the network can be reached (Mac Desk).
  final WifiInfo? wifi;

  /// The Bluetooth LE service a Mac advertises, to find it by when there's no cable or Wi-Fi.
  final String? bluetooth;
  @override
  String get t => 'welcome';
  @override
  Map<String, Object?> get fields => {'v': v, 'laptop': laptop, 'token': token, 'wifi': ?wifi?.toJson(), if (bluetooth != null) 'bluetooth': {'id': bluetooth}};
}

/// The laptop on the network: its name (Name.local), its addresses when it
/// said so, the port, and its TLS certificate (DER, base64), the only one the
/// phone accepts there.
class WifiInfo {
  const WifiInfo({required this.host, required this.addresses, required this.port, required this.cert});
  final String host, cert;
  final List<String> addresses;
  final int port;
  factory WifiInfo.fromJson(Map<String, Object?> j) => WifiInfo(
        host: j['host'] as String,
        addresses: (j['addresses'] as List).cast<String>(),
        port: j['port'] as int,
        cert: j['cert'] as String,
      );
  Map<String, Object?> toJson() => {'host': host, 'addresses': addresses, 'port': port, 'cert': cert};
}

/// [reason] is pair, token or version.
class Denied extends Msg {
  const Denied(this.reason);
  final String reason;
  @override
  String get t => 'denied';
  @override
  Map<String, Object?> get fields => {'reason': reason};
}

class Windows extends Msg {
  const Windows(this.items);
  final List<WinItem> items;
  @override
  String get t => 'windows';
  @override
  Map<String, Object?> get fields => {'items': [for (final i in items) i.toJson()]};
}

class Apps extends Msg {
  const Apps(this.items);
  final List<AppItem> items;
  @override
  String get t => 'apps';
  @override
  Map<String, Object?> get fields => {'items': [for (final i in items) i.toJson()]};
}

/// The `icon` message. Named IconMsg so it doesn't clash with Flutter's Icon.
class IconMsg extends Msg {
  const IconMsg({required this.key, required this.png});
  final String key, png;
  @override
  String get t => 'icon';
  @override
  Map<String, Object?> get fields => {'key': key, 'png': png};
}

class VolumeState extends Msg {
  const VolumeState({required this.level, required this.muted});
  final double level;
  final bool muted;
  @override
  String get t => 'volume_state';
  @override
  Map<String, Object?> get fields => {'level': level, 'muted': muted};
}

/// [state] is started or ended.
class Game extends Msg {
  const Game({required this.state, required this.name, required this.pid});
  final String state, name;
  final int pid;
  @override
  String get t => 'game';
  @override
  Map<String, Object?> get fields => {'state': state, 'name': name, 'pid': pid};
}

/// CPU and GPU in % (0..100), temperatures in °C, RAM in bytes, network in bytes/s.
class Stats extends Msg {
  const Stats({
    required this.cpu,
    this.gpu,
    this.cpuTemp,
    this.gpuTemp,
    required this.ramUsed,
    required this.ramTotal,
    required this.down,
    required this.up,
    this.fps,
    this.fpsNote,
  });
  final double cpu;
  final double? gpu, cpuTemp, gpuTemp, fps;

  /// Why there's no frame rate while a game is on, from a laptop that can say.
  final String? fpsNote;
  final int ramUsed, ramTotal;
  final double down, up;
  @override
  String get t => 'stats';
  @override
  Map<String, Object?> get fields => {
        'cpu': cpu,
        'gpu': gpu,
        'cpuTemp': cpuTemp,
        'gpuTemp': gpuTemp,
        'ramUsed': ramUsed,
        'ramTotal': ramTotal,
        'down': down,
        'up': up,
        'fps': fps,
        'fpsNote': ?fpsNote,
      };
}

/// The `error` message. Named ErrorMsg so it doesn't clash with dart:core's Error.
class ErrorMsg extends Msg {
  const ErrorMsg(this.message);
  final String message;
  @override
  String get t => 'error';
  @override
  Map<String, Object?> get fields => {'message': message};
}

/// Seek the laptop's current media to [position] seconds.
class MediaSeek extends Msg {
  const MediaSeek(this.position);
  final double position;
  @override
  String get t => 'media_seek';
  @override
  Map<String, Object?> get fields => {'position': position};
}

/// Add the current track to the player's likes, or take it out.
class MediaLike extends Msg {
  const MediaLike(this.liked);
  final bool liked;
  @override
  String get t => 'media_like';
  @override
  Map<String, Object?> get fields => {'liked': liked};
}

/// What's playing. [state] is playing, paused or stopped; [position] and
/// [duration] are seconds (duration 0: unknown); [art] is an icon_get key;
/// [liked] is whether the track is in the player's likes (null: it can't tell).
class MediaState extends Msg {
  const MediaState({
    required this.state,
    required this.title,
    required this.artist,
    required this.app,
    required this.position,
    required this.duration,
    required this.canSeek,
    this.art,
    this.liked,
  });
  final String state, title, artist, app;
  final double position, duration;
  final bool canSeek;
  final String? art;
  final bool? liked;

  factory MediaState.fromJson(Map<String, Object?> j) => MediaState(
        state: j['state'] as String,
        title: j['title'] as String,
        artist: j['artist'] as String,
        app: j['app'] as String,
        position: _d(j['position']),
        duration: _d(j['duration']),
        canSeek: j['canSeek'] as bool,
        art: j['art'] as String?,
        liked: j['liked'] as bool?,
      );

  @override
  String get t => 'media_state';
  @override
  Map<String, Object?> get fields =>
      {'state': state, 'title': title, 'artist': artist, 'app': app, 'position': position, 'duration': duration, 'canSeek': canSeek, 'art': art, 'liked': ?liked};
}

class WinItem {
  const WinItem({
    required this.hwnd,
    required this.title,
    required this.exe,
    required this.icon,
    required this.active,
    required this.minimised,
    this.tab,
  });
  final int hwnd;
  final String title, exe, icon;
  final bool active, minimised;

  /// Which of a terminal's tabs this is; null for a window as a whole.
  final int? tab;

  factory WinItem.fromJson(Map<String, Object?> j) => WinItem(
        hwnd: j['hwnd'] as int,
        title: j['title'] as String,
        exe: j['exe'] as String,
        icon: j['icon'] as String,
        active: j['active'] as bool,
        minimised: j['minimised'] as bool,
        tab: j['tab'] as int?,
      );

  Map<String, Object?> toJson() =>
      {'hwnd': hwnd, 'title': title, 'exe': exe, 'icon': icon, 'active': active, 'minimised': minimised, 'tab': ?tab};
}

class AppItem {
  const AppItem({required this.id, required this.name, required this.icon});
  final String id, name, icon;

  factory AppItem.fromJson(Map<String, Object?> j) =>
      AppItem(id: j['id'] as String, name: j['name'] as String, icon: j['icon'] as String);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'icon': icon};
}
