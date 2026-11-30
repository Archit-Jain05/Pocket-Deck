import 'dart:async';

import 'protocol/msg.dart';

/// Whether media is on, steadied so pages don't bounce: on as soon as it
/// plays, off only after a long pause, or a few seconds of nothing (a track
/// change can pass through "stopped").
class Playback {
  Playback({required this.onStart, required this.onStop});
  final void Function() onStart, onStop;

  static const pausedGrace = Duration(seconds: 30), stoppedGrace = Duration(seconds: 5);

  var on = false;
  Timer? _wait;
  String? _waitingOn;

  /// Every `media_state`'s state: playing, paused or stopped.
  void update(String state) {
    if (state == 'playing') {
      _cancel();
      if (!on) {
        on = true;
        onStart();
      }
    } else if (on && state != _waitingOn) {
      _cancel();
      _waitingOn = state;
      _wait = Timer(state == 'paused' ? pausedGrace : stoppedGrace, () {
        _waitingOn = null;
        on = false;
        onStop();
      });
    }
  }

  void _cancel() {
    _wait?.cancel();
    _waitingOn = null;
  }

  void dispose() => _cancel();
}

/// Where playback is, [age] after the laptop said.
// ponytail: assumes normal speed; send the rate if 2x podcasts drift between updates.
double positionNow(MediaState m, Duration age) {
  final p = m.position + (m.state == 'playing' ? age.inMilliseconds / 1000 : 0);
  return m.duration > 0 ? p.clamp(0, m.duration).toDouble() : p;
}

/// Seconds as 1:05 or 1:02:05.
String clock(double seconds) {
  final s = seconds.floor();
  String two(int n) => n.toString().padLeft(2, '0');
  return s < 3600 ? '${s ~/ 60}:${two(s % 60)}' : '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}';
}
