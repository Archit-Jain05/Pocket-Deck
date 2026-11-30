part of 'msg.dart';

/// The `system` message: everything the system stats screen shows beyond
/// `stats`. Loads and the page file in %, clocks in MHz, power in W, memory in
/// bytes, rates in bytes/s. Null (or an empty list) is something the laptop
/// can't read.
class SystemStats extends Msg {
  const SystemStats({
    this.cores = const [],
    this.cpuClock,
    this.commitUsed,
    this.commitLimit,
    this.pageFile,
    this.gpuAsleep = false,
    this.gpuClock,
    this.gpuMemClock,
    this.gpuMemUsed,
    this.gpuMemTotal,
    this.gpuPower,
    this.gpuPowerLimit,
    this.disks = const [],
    this.nets = const [],
    this.temps = const [],
    this.fans = const [],
    this.battery,
    this.frameMsMax,
  });

  final List<double> cores;
  final double? cpuClock, pageFile, gpuClock, gpuMemClock, gpuPower, gpuPowerLimit, frameMsMax;
  final int? commitUsed, commitLimit, gpuMemUsed, gpuMemTotal;
  final bool gpuAsleep;
  final List<DiskItem> disks;
  final List<NetItem> nets;
  final List<TempItem> temps;
  final List<FanItem> fans;
  final BatteryItem? battery;

  factory SystemStats.fromJson(Map<String, Object?> j) {
    List<T> list<T>(String key, T Function(Map<String, Object?>) item) => [for (final i in j[key] as List) item(i as Map<String, Object?>)];
    final battery = j['battery'] as Map<String, Object?>?;
    return SystemStats(
      cores: [for (final c in j['cores'] as List) _d(c)],
      cpuClock: _dn(j['cpuClock']),
      commitUsed: j['commitUsed'] as int?,
      commitLimit: j['commitLimit'] as int?,
      pageFile: _dn(j['pageFile']),
      gpuAsleep: j['gpuAsleep'] as bool,
      gpuClock: _dn(j['gpuClock']),
      gpuMemClock: _dn(j['gpuMemClock']),
      gpuMemUsed: j['gpuMemUsed'] as int?,
      gpuMemTotal: j['gpuMemTotal'] as int?,
      gpuPower: _dn(j['gpuPower']),
      gpuPowerLimit: _dn(j['gpuPowerLimit']),
      disks: list('disks', DiskItem.fromJson),
      nets: list('nets', NetItem.fromJson),
      temps: list('temps', TempItem.fromJson),
      fans: list('fans', FanItem.fromJson),
      battery: battery == null ? null : BatteryItem.fromJson(battery),
      frameMsMax: _dn(j['frameMsMax']),
    );
  }

  @override
  String get t => 'system';
  @override
  Map<String, Object?> get fields => {
        'cores': cores,
        'cpuClock': cpuClock,
        'commitUsed': commitUsed,
        'commitLimit': commitLimit,
        'pageFile': pageFile,
        'gpuAsleep': gpuAsleep,
        'gpuClock': gpuClock,
        'gpuMemClock': gpuMemClock,
        'gpuMemUsed': gpuMemUsed,
        'gpuMemTotal': gpuMemTotal,
        'gpuPower': gpuPower,
        'gpuPowerLimit': gpuPowerLimit,
        'disks': [for (final d in disks) d.toJson()],
        'nets': [for (final n in nets) n.toJson()],
        'temps': [for (final t in temps) t.toJson()],
        'fans': [for (final f in fans) f.toJson()],
        'battery': battery?.toJson(),
        'frameMsMax': frameMsMax,
      };
}

class DiskItem {
  const DiskItem({required this.name, required this.used, required this.total, this.read, this.write});
  final String name;
  final int used, total;
  final double? read, write;

  factory DiskItem.fromJson(Map<String, Object?> j) =>
      DiskItem(name: j['name'] as String, used: j['used'] as int, total: j['total'] as int, read: _dn(j['read']), write: _dn(j['write']));

  Map<String, Object?> toJson() => {'name': name, 'used': used, 'total': total, 'read': read, 'write': write};
}

class NetItem {
  const NetItem({required this.name, required this.down, required this.up});
  final String name;
  final double down, up;

  factory NetItem.fromJson(Map<String, Object?> j) => NetItem(name: j['name'] as String, down: _d(j['down']), up: _d(j['up']));

  Map<String, Object?> toJson() => {'name': name, 'down': down, 'up': up};
}

class TempItem {
  const TempItem({required this.name, required this.c});
  final String name;
  final double c;

  factory TempItem.fromJson(Map<String, Object?> j) => TempItem(name: j['name'] as String, c: _d(j['c']));

  Map<String, Object?> toJson() => {'name': name, 'c': c};
}

class FanItem {
  const FanItem({required this.name, required this.rpm});
  final String name;
  final int rpm;

  factory FanItem.fromJson(Map<String, Object?> j) => FanItem(name: j['name'] as String, rpm: j['rpm'] as int);

  Map<String, Object?> toJson() => {'name': name, 'rpm': rpm};
}

/// [watts] is positive charging, negative draining. [minutes] is to full while
/// charging, else left.
class BatteryItem {
  const BatteryItem({required this.percent, required this.charging, required this.plugged, this.watts, this.minutes});
  final double percent;
  final bool charging, plugged;
  final double? watts;
  final int? minutes;

  factory BatteryItem.fromJson(Map<String, Object?> j) => BatteryItem(
        percent: _d(j['percent']),
        charging: j['charging'] as bool,
        plugged: j['plugged'] as bool,
        watts: _dn(j['watts']),
        minutes: j['minutes'] as int?,
      );

  Map<String, Object?> toJson() => {'percent': percent, 'charging': charging, 'plugged': plugged, 'watts': watts, 'minutes': minutes};
}
