import 'package:flutter/services.dart' show PlatformException;
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'layout.dart';
import 'link/link.dart';
import 'lyrics.dart';
import 'protocol/msg.dart';
import 'sync.dart';
import 'weather.dart';
import 'widget_state.dart';

enum LinkState { searching, pairing, connected, reconnecting }

/// What the phone keeps between runs, as one JSON file in app documents.
class Store {
  Store(this.file) {
    _lastDoc = jsonEncode(syncDoc()); // what's here at the start isn't a change
  }
  final File file;
  String? token;
  String device = 'Phone';
  Layout? layout;

  /// The dock clock's weather city; null: no weather, nothing goes online.
  Place? place;

  /// The home server's dashboard address (its widget key is in secure storage, not here).
  String? serverAddress;

  /// The Bluetooth device to fall back to when there's no cable, and its name.
  String? btAddress, btName;

  /// The laptop on Wi-Fi, as it said over the cable (Mac Desk).
  WifiInfo? wifi;

  /// The Bluetooth service the laptop advertises, as it said over the cable (Mac Desk).
  String? bluetooth;

  /// Names under the icons on pinned tiles (off: bigger icons, no names).
  final showAppLabels = ValueNotifier(false);

  /// The title bar's lock: never dim or cover the screen with the clock.
  final stayBright = ValueNotifier(false);

  /// The trackpad's speed, times the usual (pointer and scroll).
  final trackpadSpeed = ValueNotifier(1.0);

  /// The title bar's row of page icons, folded away or out.
  final pagesOpen = ValueNotifier(false);

  /// Now playing shows the song's words in place of its title.
  final showLyrics = ValueNotifier(false);

  /// The best Cat Hop score.
  var gameBest = 0;

  /// Now playing shows a cassette in place of the turntable.
  final cassette = ValueNotifier(false);

  /// The clock page's face (see clock_look.dart), and each face's settings.
  final clockFace = ValueNotifier('flip');
  Map<String, Map<String, Object?>> clockLooks = {};

  /// The optional PocketDesk server account (settings sync and the Cat Hop leaderboard).
  String? syncUrl, syncEmail, syncName, syncToken;

  /// The update the person turned down (Later, Back, Cancel): the start-up check stays quiet about
  /// this version, but says so when a newer one comes out. The manual check ignores it. Not synced.
  String? rejectedUpdate;

  /// When the synced settings last changed, and the best score the server was told.
  var settingsUpdated = 0, scoreSent = 0;

  /// Called when the synced settings change, so a signed-in phone can send them.
  VoidCallback? onSettingsChanged;

  /// Counts the times synced settings replaced what was here, so the deck is built again.
  final applied = ValueNotifier(0);
  var _lastDoc = '';

  /// The settings that follow an account from phone to phone. Never the pairing, the
  /// laptop's addresses, or any key.
  Map<String, Object?> syncDoc() => {
        'showAppLabels': showAppLabels.value,
        'stayBright': stayBright.value,
        'trackpadSpeed': trackpadSpeed.value,
        'pagesOpen': pagesOpen.value,
        'showLyrics': showLyrics.value,
        'cassette': cassette.value,
        'gameBest': gameBest,
        'clockFace': clockFace.value,
        'clockLooks': clockLooks,
        'layout': layout?.toJson(),
        'place': place?.toJson(),
      };

  /// Takes the settings the server held, which were last changed at [updated].
  void applySyncDoc(Map<String, Object?> j, int updated) {
    showAppLabels.value = j['showAppLabels'] as bool? ?? showAppLabels.value;
    stayBright.value = j['stayBright'] as bool? ?? stayBright.value;
    pagesOpen.value = j['pagesOpen'] as bool? ?? pagesOpen.value;
    showLyrics.value = j['showLyrics'] as bool? ?? showLyrics.value;
    cassette.value = j['cassette'] as bool? ?? cassette.value;
    clockFace.value = j['clockFace'] as String? ?? clockFace.value;
    trackpadSpeed.value = ((j['trackpadSpeed'] as num?)?.toDouble() ?? trackpadSpeed.value).clamp(0.5, 2.5);
    gameBest = math.max(gameBest, j['gameBest'] as int? ?? 0);
    if (j['clockLooks'] case final Map<String, Object?> looks) {
      clockLooks = {for (final MapEntry(:key, :value) in looks.entries) if (value is Map<String, Object?>) key: value};
    }
    place = Place.fromJson(j['place']);
    try {
      if (j['layout'] case final Map<String, Object?> l) {
        final next = Layout.fromJson(l);
        if (next.pages.isNotEmpty) layout = next;
      }
    } on TypeError {
      // a damaged layout from the server leaves the one here
    }
    settingsUpdated = updated;
    _lastDoc = jsonEncode(syncDoc());
    applied.value++;
    save();
  }

  static Future<Store> load(File file) async {
    final s = Store(file);
    try {
      final j = jsonDecode(await file.readAsString()) as Map<String, Object?>;
      s.token = j['token'] as String?;
      s.settingsUpdated = j['settingsUpdated'] as int? ?? file.lastModifiedSync().millisecondsSinceEpoch;
      s.scoreSent = j['scoreSent'] as int? ?? 0;
      s.rejectedUpdate = j['rejectedUpdate'] as String?;
      if (j['sync'] case final Map<String, Object?> a) {
        s.syncUrl = a['url'] as String?;
        s.syncEmail = a['email'] as String?;
        s.syncName = a['name'] as String?;
        s.syncToken = a['token'] as String?;
      }
      s.device = j['device'] as String? ?? s.device;
      s.btAddress = j['btAddress'] as String?;
      s.btName = j['btName'] as String?;
      s.bluetooth = j['bluetooth'] as String?;
      s.showAppLabels.value = j['showAppLabels'] as bool? ?? false;
      s.stayBright.value = j['stayBright'] as bool? ?? false;
      s.pagesOpen.value = j['pagesOpen'] as bool? ?? false;
      s.showLyrics.value = j['showLyrics'] as bool? ?? false;
      s.cassette.value = j['cassette'] as bool? ?? false;
      s.gameBest = j['gameBest'] as int? ?? 0;
      s.clockFace.value = j['clockFace'] as String? ?? 'flip';
      if (j['clockLooks'] case final Map<String, Object?> looks) {
        s.clockLooks = {for (final MapEntry(:key, :value) in looks.entries) if (value is Map<String, Object?>) key: value};
      }
      s.trackpadSpeed.value = ((j['trackpadSpeed'] as num?)?.toDouble() ?? 1).clamp(0.5, 2.5);
      s.place = Place.fromJson(j['place']);
      s.serverAddress = j['serverAddress'] as String?;
      try {
        if (j['wifi'] case final Map<String, Object?> w) s.wifi = WifiInfo.fromJson(w);
      } on TypeError {
        // unreadable: learnt again on the cable
      }
      try {
        final layout = j['layout'];
        if (layout is Map<String, Object?>) s.layout = Layout.fromJson(layout);
        if (s.layout?.pages.isEmpty ?? false) s.layout = null;
      } on TypeError {
        // a damaged layout costs only the layout, not the pairing
      }
    } on FileSystemException {
      // first run
    } on FormatException {
      // unreadable: start over, as if unpaired
    }
    s._lastDoc = jsonEncode(s.syncDoc());
    return s;
  }

  Future<void> _saving = Future.value();

  /// Saves what's here now. Saves run one after another in the order asked
  /// (callers often don't wait), so the last one asked for is what's kept.
  Future<void> save() {
    final doc = jsonEncode(syncDoc());
    if (doc != _lastDoc) {
      _lastDoc = doc;
      settingsUpdated = DateTime.now().millisecondsSinceEpoch;
      onSettingsChanged?.call();
    }
    final json = jsonEncode({'settingsUpdated': settingsUpdated, 'scoreSent': scoreSent, 'rejectedUpdate': rejectedUpdate, 'sync': {'url': syncUrl, 'email': syncEmail, 'name': syncName, 'token': syncToken}, 'token': token, 'device': device, 'btAddress': btAddress, 'btName': btName, 'showAppLabels': showAppLabels.value, 'stayBright': stayBright.value, 'trackpadSpeed': trackpadSpeed.value, 'pagesOpen': pagesOpen.value, 'showLyrics': showLyrics.value, 'cassette': cassette.value, 'gameBest': gameBest, 'clockFace': clockFace.value, 'clockLooks': clockLooks, 'layout': layout?.toJson(), 'place': place?.toJson(), 'serverAddress': serverAddress, 'wifi': wifi?.toJson(), 'bluetooth': bluetooth});
    return _saving = _saving.catchError((Object _) {}).then((_) => _write(json));
  }

  Future<void> _write(String json) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(json);
    await tmp.rename(file.path);
  }
}

/// The conversation with the laptop: connects, pairs, keeps what the laptop
/// last said, and reconnects every [retry] whenever the link drops.
class Session {
  Session({
    required this.open,
    required this.store,
    this.abort,
    this.retry = const Duration(seconds: 5),
    this.iconTimeout = const Duration(seconds: 15), // Bluetooth is slow
    this.heartbeat = const Duration(seconds: 3),
    this.deadAfter = const Duration(seconds: 9),
  }) {
    stats.addListener(() {
      final s = stats.value;
      if (s == null) return;
      statsHistory.add(s);
      if (statsHistory.length > 60) statsHistory.removeAt(0);
    });
  }

  /// The last 60 stats (a minute), kept here so swiping away doesn't lose them.
  final statsHistory = <Stats>[];

  final Future<Link> Function() open;

  /// Makes a connect in progress give up (Bluetooth's can otherwise sit there).
  final void Function()? abort;
  final Store store;

  /// The optional account on a PocketDesk server.
  late final sync = Sync(store);
  final Duration retry, iconTimeout;

  /// A ping every [heartbeat]; once the laptop has answered one, [deadAfter] of silence drops the link and reconnects.
  final Duration heartbeat, deadAfter;
  final _heard = Stopwatch();
  var _laptopPongs = false;

  final state = ValueNotifier(LinkState.searching);

  /// Why the last try to reach the laptop failed (the Bluetooth one, if that is being tried), for the connect screen.
  final problem = ValueNotifier<String?>(null);

  /// Bumped when another laptop is picked on the connect screen.
  final picked = ValueNotifier(0);
  final laptop = ValueNotifier<String?>(null);
  final windows = ValueNotifier<List<WinItem>>(const []);
  final apps = ValueNotifier<List<AppItem>>(const []);
  final commands = ValueNotifier<List<CommandItem>>(const []);
  final stats = ValueNotifier<Stats?>(null);
  final system = ValueNotifier<SystemStats?>(null);
  final game = ValueNotifier<Game?>(null);
  final volume = ValueNotifier<VolumeState?>(null);
  final controls = ValueNotifier<SystemState?>(null);
  final buds = ValueNotifier<BudsState?>(null);

  final media = ValueNotifier<MediaState?>(null);

  /// Lyrics found this run, by "title\nartist".
  final lyrics = <String, Lyrics>{};

  /// The full screen lyrics are up.
  final lyricsOnScreen = ValueNotifier(false);

  /// The keyboard page is typing with the phone's keyboard: the app sees no
  /// touches then, so the screen mustn't count itself idle.
  final typingOnPhone = ValueNotifier(false);

  /// How long ago [media] arrived, to move its position on.
  final mediaAge = Stopwatch()..start();

  /// The AI limits, batteries and To Do pages' data.
  final widgets = WidgetState();

  /// True after the laptop turned down a code; false again on the next try.
  final pairFailed = ValueNotifier(false);

  Link? _link;
  var _running = false;
  var _everConnected = false;
  final _icons = <String, Uint8List>{};
  final _iconWaits = <String, Future<Uint8List?>>{};
  final _iconArrived = <String, Completer<Uint8List?>>{};

  void start() {
    if (_running) return;
    _running = true;
    _loop();
  }

  Completer<void>? _wake;
  var _now = false;

  /// The refresh button: drop whatever link there is, or is being made, and try again at once.
  void reconnectNow() {
    _now = true;
    problem.value = null;
    abort?.call();
    _link?.close();
    if (_wake case final w? when !w.isCompleted) w.complete();
  }

  void stop() {
    _running = false;
    _link?.close();
  }

  Future<void> _loop() async {
    while (_running) {
      try {
        final link = _link = await open();
        if (!_running) {
          await link.close();
          break;
        }
        link.send(Hello(v: 1, device: store.device, token: store.token).encode());
        _heard
          ..reset()
          ..start();
        _laptopPongs = false; // an older laptop never answers: then silence proves nothing
        var answered = false; // but every laptop answers hello: none at all means a dead link
        final beat = Timer.periodic(heartbeat, (_) {
          if ((_laptopPongs || !answered) && _heard.elapsed > deadAfter) {
            link.close();
          } else {
            link.send(const Ping().encode());
          }
        });
        try {
          await for (final line in link.lines) {
            answered = true;
            _onLine(line);
          }
        } finally {
          beat.cancel();
        }
      } catch (e) {
        // refused, timed out or broken: retry below
        problem.value = e is PlatformException ? (e.message ?? e.code) : '$e';
      }
      _link = null;
      if (!_running) break;
      state.value = _everConnected ? LinkState.reconnecting : LinkState.searching;
      if (!_now) {
        final wake = _wake = Completer<void>();
        final wait = Timer(retry, () {
          if (!wake.isCompleted) wake.complete();
        });
        await wake.future;
        wait.cancel();
      }
      _now = false;
    }
  }

  void _onLine(String line) {
    _heard.reset();
    final Msg m;
    try {
      m = Msg.parse(line);
    } on FormatException {
      return;
    }
    switch (m) {
      case Welcome(:final laptop, :final token, :final wifi, :final bluetooth):
        store.token = token;
        // only the laptop that just answered: none if it doesn't listen there
        store.wifi = wifi;
        store.bluetooth = bluetooth;
        unawaited(store.save());
        this.laptop.value = laptop;
        _everConnected = true;
        problem.value = null;
        pairFailed.value = false;
        state.value = LinkState.connected;
      case Denied(:final reason) when reason != 'version':
        if (state.value == LinkState.pairing) pairFailed.value = true;
        state.value = LinkState.pairing;
      case Pong():
        _laptopPongs = true;
      case Windows(:final items):
        windows.value = items;
      case Apps(:final items):
        apps.value = items;
      case Commands(:final items):
        commands.value = items;
      case IconMsg(:final key, :final png):
        final bytes = base64Decode(png);
        // Artwork is big and changes with every track: keep only the latest.
        if (key.startsWith('art:')) _icons.removeWhere((k, _) => k.startsWith('art:'));
        _icons[key] = bytes;
        _iconArrived.remove(key)?.complete(bytes);
        _keepIcon(key, bytes);
      case VolumeState():
        volume.value = m;
      case Game():
        game.value = m;
      case Stats():
        stats.value = m;
      case StatsHistory(:final items) when items.isNotEmpty:
        statsHistory
          ..clear()
          ..addAll(items.take(items.length - 1));
        stats.value = items.last; // its listener adds it and redraws
      case SystemStats():
        system.value = m;
      case SystemState():
        controls.value = m;
      case BudsState():
        buds.value = m;
      case MediaState():
        mediaAge.reset();
        media.value = m;
      case AiLimits() || Batteries() || TodoState() || ClaudeState() || GitHubState() || ErrorMsg():
        widgets.take(m);
      default:
        break;
    }
  }

  void send(Msg m) => _link?.send(m.encode());

  Future<void> pair(String code) async {
    pairFailed.value = false;
    send(Pair(code: code, device: store.device));
  }

  /// Icons kept on the phone between runs, so they are asked for once: over
  /// Bluetooth each takes a while to come. Artwork changes too often to keep.
  /// ponytail: kept forever; an app whose icon changes keeps the old one until
  /// the app's data is cleared.
  File? _iconFile(String key) =>
      key.startsWith('art:') || !RegExp(r'^[A-Za-z0-9_.-]+$').hasMatch(key) ? null : File('${store.file.parent.path}/icons/$key.png');

  void _keepIcon(String key, Uint8List bytes) {
    final f = _iconFile(key);
    if (f == null) return;
    f.parent.create(recursive: true).then((_) => f.writeAsBytes(bytes)).ignore();
  }

  /// An icon PNG from the laptop, cached in memory and on the phone; null if it doesn't arrive in time.
  Future<Uint8List?> icon(String key) {
    final have = _icons[key];
    if (have != null) return SynchronousFuture(have);
    final kept = _iconFile(key);
    if (kept != null && kept.existsSync()) {
      try {
        return SynchronousFuture(_icons[key] = kept.readAsBytesSync());
      } on FileSystemException {
        // unreadable: ask the laptop again
      }
    }
    return _iconWaits[key] ??= () async {
      final arrived = _iconArrived[key] = Completer<Uint8List?>();
      send(IconGet(key));
      final bytes = await arrived.future.timeout(iconTimeout, onTimeout: () => null);
      _iconArrived.remove(key);
      _iconWaits.remove(key);
      return bytes;
    }();
  }
}
