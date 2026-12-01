import 'dart:convert';

import 'weather.dart' show Fetch;

/// One line of a song, [at] seconds in (0 when the words aren't timed).
class LyricLine {
  const LyricLine(this.at, this.text);
  final double at;
  final String text;
}

class Lyrics {
  const Lyrics(this.lines, {this.synced = true, this.instrumental = false});
  final List<LyricLine> lines;
  final bool synced, instrumental;
}

final _stamp = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');

/// Time-stamped lyrics ("[01:02.50] words"); other lines are skipped.
List<LyricLine> parseLrc(String text) {
  final lines = <LyricLine>[];
  for (final row in text.split('\n')) {
    final stamps = <double>[];
    var rest = row.trim();
    for (var m = _stamp.matchAsPrefix(rest); m != null; m = _stamp.matchAsPrefix(rest)) {
      stamps.add(int.parse(m[1]!) * 60 + double.parse(m[2]!));
      rest = rest.substring(m.end).trimLeft();
    }
    // a timed line with no words is a break in the singing
    for (final at in stamps) {
      lines.add(LyricLine(at, rest.isEmpty ? '♪' : rest));
    }
  }
  return lines..sort((a, b) => a.at.compareTo(b.at));
}

/// The line being sung [seconds] in: the last that has started, or -1.
int lineAt(List<LyricLine> lines, double seconds) {
  var i = -1;
  while (i + 1 < lines.length && lines[i + 1].at <= seconds) {
    i++;
  }
  return i;
}

const _close = 5.0; // seconds: further apart than this is another recording

/// "Song (feat. X) - Radio Edit" → "Song".
String _plainName(String title) {
  final name = title.split(' - ').first.replaceAll(RegExp(r'\s*[(\[].*?[)\]]'), '').trim();
  return name.isEmpty ? title : name;
}

Lyrics? _read(Object? j) {
  if (j is! Map) return null;
  if (j['instrumental'] == true) return const Lyrics([], instrumental: true);
  if (j['syncedLyrics'] case final String s) {
    if (parseLrc(s) case final lines when lines.isNotEmpty) return Lyrics(lines);
  }
  if (j['plainLyrics'] case final String s when s.trim().isNotEmpty) {
    return Lyrics([for (final l in s.trim().split('\n')) LyricLine(0, l.trim())], synced: false);
  }
  return null;
}

Object? _decode(String? body) {
  if (body == null) return null;
  try {
    return jsonDecode(body);
  } on FormatException {
    return null;
  }
}

/// The song's words from lrclib.net, a free lyrics database. Only the title,
/// artist and length are sent. Null if it has none, or can't be reached.
Future<Lyrics?> fetchLyrics(String title, String artist, double duration, Fetch fetch) async {
  final exact = _read(_decode(await fetch(Uri.https('lrclib.net', '/api/get', {
    'track_name': title,
    'artist_name': artist,
    if (duration > 0) 'duration': '${duration.round()}',
  }))));
  if (exact != null) return exact;
  final found = _decode(await fetch(Uri.https('lrclib.net', '/api/search', {'track_name': _plainName(title), 'artist_name': artist})));
  if (found is! List) return null;
  double off(Object? r) => r is Map && r['duration'] is num && duration > 0 ? ((r['duration'] as num) - duration).abs().toDouble() : 0;
  final near = [for (final r in found) if (off(r) <= _close) r]..sort((a, b) => off(a).compareTo(off(b)));
  final read = [for (final r in near) ?_read(r)];
  // timed words first, whichever is nearest in length
  return read.where((l) => l.synced && !l.instrumental).firstOrNull ?? read.firstOrNull;
}
