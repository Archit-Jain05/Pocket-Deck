import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/lyrics.dart';

void main() {
  test('time-stamped lines are read in order; tags are skipped and gaps marked', () {
    final lines = parseLrc('[ar:Someone]\n[00:12.50] Second\n[00:01.33]First\n[01:02.00]\nnot a line\n[00:20.00][00:40.00] Chorus');
    expect([for (final l in lines) (l.at, l.text)], [(1.33, 'First'), (12.5, 'Second'), (20.0, 'Chorus'), (40.0, 'Chorus'), (62.0, '♪')]);
  });

  test('the line being sung is the last one that has started', () {
    final lines = parseLrc('[00:05.00]a\n[00:10.00]b');
    expect([for (final t in [0.0, 5.0, 9.9, 10.0, 500.0]) lineAt(lines, t)], [-1, 0, 0, 1, 1]);
    expect(lineAt(const [], 3), -1);
  });

  group('asking lrclib.net', () {
    late List<Uri> asked;
    Future<String?> Function(Uri) answers(Map<String, Object?> byPath) => (url) async {
          asked.add(url);
          final a = byPath[url.path];
          return a == null ? null : jsonEncode(a);
        };
    setUp(() => asked = []);

    Map<String, Object?> record({double duration = 200, String? synced, String? plain, bool instrumental = false}) =>
        {'duration': duration, 'syncedLyrics': synced, 'plainLyrics': plain, 'instrumental': instrumental};

    test('sends only the title, artist and length', () async {
      final found = await fetchLyrics('Song & Dance', 'Band', 201.4, answers({'/api/get': record(synced: '[00:01.00]hi')}));
      expect(asked.single.host, 'lrclib.net');
      expect(asked.single.scheme, 'https');
      expect(asked.single.queryParameters, {'track_name': 'Song & Dance', 'artist_name': 'Band', 'duration': '201'});
      expect(found!.synced, isTrue);
      expect(found.lines.single.text, 'hi');
    });

    test('searches by the plain song name when there is no exact match, and takes the closest', () async {
      final found = await fetchLyrics('Song (feat. Someone) - Radio Edit', 'Band', 200, answers({
        '/api/search': [
          record(duration: 260, synced: '[00:01.00]wrong length'),
          record(duration: 201, plain: 'plain only'),
          record(duration: 203, synced: '[00:01.00]this one'),
        ],
      }));
      expect(asked.last.path, '/api/search');
      expect(asked.last.queryParameters, {'track_name': 'Song', 'artist_name': 'Band'});
      expect(found!.lines.single.text, 'this one'); // timed beats a nearer untimed one
    });

    test('untimed words when that is all there is', () async {
      final found = await fetchLyrics('Song', 'Band', 200, answers({'/api/get': record(plain: 'one\ntwo\n')}));
      expect(found!.synced, isFalse);
      expect([for (final l in found.lines) l.text], ['one', 'two']);
    });

    test('an instrumental says so, and nothing found is null', () async {
      expect((await fetchLyrics('S', 'B', 200, answers({'/api/get': record(instrumental: true)})))!.instrumental, isTrue);
      expect(await fetchLyrics('S', 'B', 200, answers({'/api/search': [record(duration: 400, synced: '[00:01.00]x')]})), isNull);
      expect(await fetchLyrics('S', 'B', 200, (_) async => 'not json'), isNull);
    });
  });
}
