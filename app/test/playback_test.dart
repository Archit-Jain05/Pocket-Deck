import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdeck/playback.dart';
import 'package:pocketdeck/protocol/msg.dart';
import 'package:pocketdeck/session.dart';

import 'media_fakes.dart';
import 'session_test.dart' show FakeLink, settle;

void main() {
  group('playback, steadied', () {
    late List<String> events;
    late Playback playback;
    setUp(() {
      events = [];
      playback = Playback(onStart: () => events.add('start'), onStop: () => events.add('stop'));
    });

    Future<void> wait(WidgetTester tester, int seconds) => tester.pump(Duration(seconds: seconds));

    testWidgets('starts at once, and only once', (tester) async {
      playback.update('playing');
      playback.update('playing');
      expect(events, ['start']);
      expect(playback.on, isTrue);
    });

    testWidgets('a short pause is not a stop', (tester) async {
      playback.update('playing');
      playback.update('paused');
      await wait(tester, 29);
      playback.update('playing');
      await wait(tester, 60);
      expect(events, ['start']);
    });

    testWidgets('a long pause is a stop, and playing starts again', (tester) async {
      playback.update('playing');
      playback.update('paused');
      await wait(tester, 20);
      playback.update('paused'); // a seek while paused doesn't start the wait over
      await wait(tester, 11);
      expect(events, ['start', 'stop']);
      playback.update('playing');
      expect(events, ['start', 'stop', 'start']);
      playback.dispose();
    });

    testWidgets('a gap between tracks is not a stop', (tester) async {
      playback.update('playing');
      playback.update('stopped');
      await wait(tester, 4);
      playback.update('playing');
      await wait(tester, 60);
      expect(events, ['start']);
    });

    testWidgets('nothing playing for a few seconds is a stop, even after a pause', (tester) async {
      playback.update('playing');
      playback.update('paused');
      playback.update('stopped'); // the player was closed
      await wait(tester, 6);
      expect(events, ['start', 'stop']);
    });

    testWidgets('paused or stopped without having played does nothing', (tester) async {
      playback.update('paused');
      playback.update('stopped');
      await wait(tester, 60);
      expect(events, isEmpty);
    });
  });

  test('the position moves on while playing, up to the end', () {
    expect(positionNow(media(position: 10, duration: 100), const Duration(milliseconds: 4500)), 14.5);
    expect(positionNow(media(state: 'paused', position: 10, duration: 100), const Duration(seconds: 4)), 10);
    expect(positionNow(media(position: 98, duration: 100), const Duration(seconds: 30)), 100);
    expect(positionNow(media(position: 98, duration: 0), const Duration(seconds: 30)), 128); // a live stream
  });

  test('times read as a player shows them', () {
    expect([clock(0), clock(65.9), clock(3600 + 125)], ['0:00', '1:05', '1:02:05']);
  });

  test('only the latest artwork is kept', () async {
    final dir = await Directory.systemTemp.createTemp('deck');
    final link = FakeLink();
    final session = Session(open: () async => link, store: Store(File('${dir.path}/s.json')), iconTimeout: const Duration(milliseconds: 50))..start();
    await settle();
    final png = base64Encode([1, 2, 3]);
    link.receive(IconMsg(key: 'app', png: png));
    link.receive(IconMsg(key: 'art:one', png: png));
    link.receive(IconMsg(key: 'art:two', png: png));
    link.receive(media());
    await settle();
    expect(session.media.value!.title, 'Weightless');
    expect(await session.icon('art:two'), [1, 2, 3]);
    expect(await session.icon('app'), [1, 2, 3]);
    expect(link.sent.whereType<IconGet>(), isEmpty);
    expect(await session.icon('art:one'), isNull); // asked for again: it was dropped
    expect(link.sent.whereType<IconGet>().single.key, 'art:one');
    session.stop();
    await dir.delete(recursive: true);
  });
}
