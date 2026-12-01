import 'dart:async';

import 'package:flutter/material.dart';

import '../look/look.dart';
import '../lyrics.dart';
import '../playback.dart';
import '../protocol/msg.dart';
import '../session.dart';
import '../weather.dart' show Fetch;

/// The words of what's playing: timed lyrics follow the song, the line being
/// sung large and bright; untimed ones scroll by hand.
class LyricsView extends StatefulWidget {
  const LyricsView({super.key, required this.session, required this.media, required this.fetch});
  final Session session;
  final MediaState media;
  final Fetch fetch;

  @override
  State<LyricsView> createState() => _LyricsViewState();
}

class _LyricsViewState extends State<LyricsView> {
  static const _lead = 0.3; // seconds: show a line just as it starts to be sung
  late final Timer _tick;
  Lyrics? _words;
  var _looking = true;
  var _line = -1;
  var _ask = 0; // only the latest song's answer counts

  MediaState get m => widget.media;
  String get _key => '${m.title}\n${m.artist}';

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(milliseconds: 250), (_) => _follow());
    _find();
  }

  @override
  void didUpdateWidget(LyricsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if ('${oldWidget.media.title}\n${oldWidget.media.artist}' != _key) {
      _find();
    } else {
      _line = _now();
    }
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  Future<void> _find() async {
    final ask = ++_ask;
    final key = _key;
    _words = widget.session.lyrics[key];
    _looking = _words == null;
    _line = _now();
    if (!_looking) return;
    final found = await fetchLyrics(m.title, m.artist, m.duration, widget.fetch);
    if (found != null) widget.session.lyrics[key] = found; // a miss is asked again next time
    if (!mounted || ask != _ask) return;
    setState(() {
      _words = found;
      _looking = false;
      _line = _now();
    });
  }

  int _now() => _words == null || !_words!.synced ? -1 : lineAt(_words!.lines, positionNow(m, widget.session.mediaAge.elapsed) + _lead);

  void _follow() {
    final line = _now();
    if (line != _line) setState(() => _line = line);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final words = _words;
    Widget note(String text) => Center(child: Text(text, style: t.bodyLarge!.copyWith(color: C.muted)));
    if (_looking) return note('Finding lyrics…');
    if (words == null) return note('No lyrics for this song');
    if (words.instrumental) return note('♪ Instrumental');
    if (!words.synced) {
      return ListView(
        key: ValueKey(_key),
        padding: EdgeInsets.zero,
        children: [for (final l in words.lines) Text(l.text, textAlign: TextAlign.center, style: t.bodyLarge)],
      );
    }
    // The line being sung, with its neighbours above and below.
    Widget line(int i, {bool now = false}) {
      final text = i >= 0 && i < words.lines.length ? words.lines[i].text : '';
      return Text(
        text,
        textAlign: TextAlign.center,
        maxLines: now ? 2 : 1,
        overflow: TextOverflow.ellipsis,
        style: now ? t.titleLarge!.copyWith(color: C.text, fontWeight: FontWeight.w600) : t.bodyMedium!.copyWith(color: C.muted),
      );
    }

    final at = _line;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 250),
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: SlideTransition(position: Tween(begin: const Offset(0, 0.15), end: Offset.zero).animate(a), child: child),
      ),
      // Scaled down, whole, where there isn't height for all of it.
      child: LayoutBuilder(
        key: ValueKey(at),
        builder: (context, box) => Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: box.maxWidth,
              child: Column(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                line(at - 1),
                at < 0 ? Text('♪', style: t.titleLarge!.copyWith(color: C.text)) : line(at, now: true),
                line(at + 1),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
