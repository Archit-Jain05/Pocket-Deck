import 'dart:async';

import 'package:flutter/material.dart';

import '../look/look.dart';
import '../lyrics.dart';
import '../playback.dart';
import '../protocol/msg.dart';
import '../session.dart';
import '../weather.dart' show Fetch;

/// The words of what's playing. Timed lyrics roll like film credits: the line
/// being sung large, glowing and centred, the rest smaller and fading away
/// above and below. Untimed ones scroll by hand.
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
  static const _long = 34; // characters: more than about two rows' worth
  late final Timer _tick;
  Lyrics? _words;
  var _looking = true;
  var _line = -1;
  var _ask = 0; // only the latest song's answer counts
  var _keys = <GlobalKey>[]; // one per line, to bring it to the middle
  Object? _placed; // the line and height last centred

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
    _placed = null;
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
        children: [for (final l in words.lines) Text(l.text, textAlign: TextAlign.center, style: t.titleLarge)],
      );
    }
    return LayoutBuilder(builder: (context, box) => _roll(context, words, box.maxHeight));
  }

  /// Brings the line being sung to the middle, after this frame has laid it out.
  void _centre(int line, double height, Duration over) {
    final place = (_key, line, height);
    if (place == _placed) return;
    final first = _placed == null;
    _placed = place;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || line >= _keys.length) return;
      if (_keys[line].currentContext case final c?) {
        Scrollable.ensureVisible(c, alignment: 0.5, duration: first ? Duration.zero : over, curve: Curves.easeInOutCubic);
      }
    });
  }

  Widget _roll(BuildContext context, Lyrics words, double height) {
    final still = MediaQuery.disableAnimationsOf(context);
    final over = still ? Duration.zero : const Duration(milliseconds: 550);
    // Three rows of the sung line always fit.
    final size = (height / 5.5).clamp(20.0, 72.0);
    if (_keys.length != words.lines.length) _keys = [for (final _ in words.lines) GlobalKey()];
    final at = _line;
    final half = height / 2;
    _centre(at < 0 ? 0 : at, height, over);
    final style = Theme.of(context).textTheme.headlineSmall!.copyWith(fontSize: size, height: 1.15, fontWeight: FontWeight.w700, letterSpacing: -0.3);
    Widget line(int i) {
      final now = i == at;
      final away = at < 0 ? i + 1 : (i - at).abs();
      return Padding(
        key: _keys[i],
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: AnimatedOpacity(
          opacity: now ? 1 : (away == 1 ? 0.45 : 0.2),
          duration: over,
          child: AnimatedScale(
            scale: now ? 1 : 0.68, // laid out full size, so nothing reflows as it grows
            duration: over,
            curve: Curves.easeOutCubic,
            child: Text(
              words.lines[i].text,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: style.copyWith(
                // a long line is set a little smaller, so its neighbours still show
                fontSize: words.lines[i].text.length > _long ? size * 0.8 : size,
                color: now ? const Color(0xFFFFFFFF) : const Color(0xFFC9D4EA),
                shadows: now ? [Shadow(color: C.accent.withValues(alpha: 0.65), blurRadius: 24), const Shadow(color: Color(0xCC000000), blurRadius: 6, offset: Offset(0, 2))] : null,
              ),
            ),
          ),
        ),
      );
    }

    return ShaderMask(
      key: const ValueKey('lyrics'),
      // fading out of the dark at the top and back into it at the bottom
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) => const LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [Color(0x00000000), Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
        stops: [0, 0.24, 0.76, 1],
      ).createShader(r),
      child: SingleChildScrollView(
        key: ValueKey(_key),
        physics: const NeverScrollableScrollPhysics(),
        // room for the first and last lines to reach the middle
        padding: EdgeInsets.symmetric(vertical: half),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [for (var i = 0; i < words.lines.length; i++) line(i)]),
      ),
    );
  }
}

/// The cover, hugely enlarged and darkened, as the light behind the lyrics.
class LyricsBackdrop extends StatefulWidget {
  const LyricsBackdrop({super.key, required this.session, required this.art});
  final Session session;
  final String art;

  @override
  State<LyricsBackdrop> createState() => _LyricsBackdropState();
}

class _LyricsBackdropState extends State<LyricsBackdrop> {
  late final _bytes = widget.session.icon(widget.art);

  /// [child], clear at the first and last [stops] between [from] and [to].
  Widget _fade(Alignment from, Alignment to, List<double> stops, Widget child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: (r) => LinearGradient(
          begin: from,
          end: to,
          // the last stop pair is opaque when it sits at the very end
          colors: [const Color(0x00000000), const Color(0xFF000000), const Color(0xFF000000), Color(stops[2] == 1 ? 0xFF000000 : 0x00000000)],
          stops: stops,
        ).createShader(r),
        child: child,
      );

  @override
  Widget build(BuildContext context) => IgnorePointer(
        key: const ValueKey('backdrop'),
        child: RepaintBoundary(
          child: FutureBuilder(
            future: _bytes,
            builder: (context, snap) => snap.data == null
                ? const SizedBox.shrink()
                // fading to nothing at the sides and the top, so it has no edges
                : _fade(
                    Alignment.centerLeft,
                    Alignment.centerRight,
                    const [0, 0.16, 0.84, 1],
                    _fade(
                      Alignment.topCenter,
                      Alignment.bottomCenter,
                      const [0, 0.35, 1, 1],
                      Stack(fit: StackFit.expand, children: [
                        // A dozen pixels stretched over the screen is a soft blur, at no cost.
                        Image.memory(snap.data!, cacheWidth: 12, fit: BoxFit.cover, filterQuality: FilterQuality.medium, gaplessPlayback: true),
                        const ColoredBox(color: Color(0xBF000000)), // dark enough to read on
                      ]),
                    ),
                  ),
          ),
        ),
      );
}
