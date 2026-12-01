import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/protocol/line_codec.dart';
import 'package:pocketdeck/protocol/msg.dart';

void main() {
  final fixtures = Directory('../protocol/fixtures')
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.json'))
      .toList()
    ..sort((a, b) => a.path.compareTo(b.path));

  test('there are fixtures', () => expect(fixtures.length, greaterThanOrEqualTo(20)));

  for (final f in fixtures) {
    test('every fixture round-trips: ${f.uri.pathSegments.last}', () {
      final line = f.readAsStringSync().trim();
      expect(jsonDecode(Msg.parse(line).encode()), equals(jsonDecode(line)));
    });
  }

  test('liked travels only when the player can tell (Mac Desk); media_like asks for it', () {
    const line = '{"t":"media_state","state":"playing","title":"a","artist":"b","app":"Music","position":1,"duration":2,"canSeek":true,"art":null,"liked":true}';
    expect(jsonDecode(Msg.parse(line).encode()), equals(jsonDecode(line)));
    expect((Msg.parse(line) as MediaState).liked, isTrue);
    expect(jsonDecode(const MediaState(state: 'stopped', title: '', artist: '', app: '', position: 0, duration: 0, canSeek: false).encode()), isNot(contains('liked')));
    expect(Msg.parse('{"t":"media_like","liked":false}'), isA<MediaLike>().having((m) => m.liked, 'liked', false));
  });

  test('type may come after other fields', () {
    expect(Msg.parse('{"id":"a1","t":"launch"}'), isA<Launch>().having((m) => m.id, 'id', 'a1'));
  });

  test('unknown type throws', () {
    expect(() => Msg.parse('{"t":"format_c"}'), throwsFormatException);
  });

  test('a field of the wrong type throws', () {
    expect(() => Msg.parse('{"t":"launch","id":7}'), throwsFormatException);
  });

  test('bad json throws', () {
    expect(() => Msg.parse('{"t":'), throwsFormatException);
  });

  test('codec joins split lines and splits joined ones', () {
    final c = LineCodec();
    expect(c.add(utf8.encode('{"t":"ap')), isEmpty);
    expect(c.add(utf8.encode('ps_get"}\n{"t":"apps_get"}\n')), ['{"t":"apps_get"}', '{"t":"apps_get"}']);
  });

  test('a multi-byte character split across two chunks survives', () {
    final c = LineCodec();
    final bytes = utf8.encode('"🎮"\n');
    expect(c.add(bytes.sublist(0, 3)), isEmpty);
    expect(c.add(bytes.sublist(3)), ['"🎮"']);
  });

  test('codec drops a trailing carriage return', () {
    expect(LineCodec().add(utf8.encode('{"t":"apps_get"}\r\n')), ['{"t":"apps_get"}']);
  });

  test('codec rejects a line over one mebibyte', () {
    expect(() => LineCodec().add(List.filled(1048577, 0x61)), throwsFormatException);
  });

  test('codec accepts a line of exactly one mebibyte', () {
    expect(LineCodec().add([...List.filled(1048576, 0x61), 0x0A]).single.length, 1048576);
  });
}
