import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../playback.dart';
import '../protocol/msg.dart';
import '../session.dart';
import '../weather.dart' show Fetch, httpFetch;
import 'cassette.dart';
import 'cdj_button.dart';
import 'custom_page.dart';
import 'lyrics_screen.dart';
import 'lyrics_view.dart';
import 'turntable.dart';

/// What's playing on the laptop: the turntable card (cover and track), a
/// progress bar to seek with and DJ-deck transport buttons, with the volume
/// upright down the right side. With lyrics on, the words take the room and a
/// blurred copy of the cover fills the dark behind them. Fits one screen.
class MediaPage extends StatelessWidget {
  const MediaPage({super.key, required this.session, this.fetch = httpFetch});
  final Session session;
  final Fetch fetch; // for the lyrics

  /// A small round button beside the transport.
  Widget _small(
    String tooltip,
    IconData icon,
    Color colour,
    VoidCallback onPressed,
  ) => SizedBox.square(
    dimension: 40,
    child: IconButton(
      tooltip: tooltip,
      style: roundButton(),
      padding: EdgeInsets.zero,
      icon: Icon(icon, size: 18, color: colour),
      onPressed: onPressed,
    ),
  );

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.media,
    builder: (context, m, _) {
      if (m == null || (m.state == 'stopped' && m.title.isEmpty))
        return _Idle(session: session);
      final t = Theme.of(context).textTheme;
      final playing = m.state == 'playing';
      Widget skip(String label, IconData icon, String op, double size) =>
          SizedBox.square(
            dimension: size,
            child: CdjButton(
              label: label,
              colour: C.watch,
              onTap: () => session.send(Media(op)),
              child: Icon(icon),
            ),
          );
      return ValueListenableBuilder(
        valueListenable: session.store.showLyrics,
        builder: (context, words, _) => Stack(
          fit: StackFit.expand,
          children: [
            if (words && m.art != null)
              LyricsBackdrop(
                key: ValueKey(m.art),
                session: session,
                art: m.art!,
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: LayoutBuilder(
                builder: (context, box) {
                  final side = math.min(box.maxHeight, box.maxWidth * 0.42);
                  // Smaller while the words are up, to give them the height.
                  final play = [
                    words ? 64.0 : 76.0,
                    box.maxHeight * 0.28,
                    (box.maxWidth - side) * 0.18,
                  ].reduce(math.min);
                  return Row(
                    spacing: 24,
                    children: [
                      SizedBox.square(
                        dimension: side,
                        child: ValueListenableBuilder(
                          valueListenable: session.store.cassette,
                          builder: (context, tape, _) => tape
                              ? Cassette(session: session, media: m)
                              : Turntable(session: session, media: m),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // The track, or its words.
                            Expanded(
                              child: words
                                  ? LyricsView(
                                      session: session,
                                      media: m,
                                      fetch: fetch,
                                    )
                                  : Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        // The title gives way first on a short screen.
                                        Flexible(
                                          child: Text(
                                            m.title,
                                            style: t.headlineSmall,
                                            textAlign: TextAlign.center,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                        Text(
                                          m.artist,
                                          style: t.titleMedium!.copyWith(
                                            color: C.muted,
                                          ),
                                          textAlign: TextAlign.center,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ],
                                    ),
                            ),
                            const SizedBox(height: 8),
                            MediaProgress(session: session),
                            SizedBox(height: words ? 8 : 24),
                            SizedBox(
                              height: play,
                              // scaled down together where the column is narrow
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: SizedBox(
                                  height: play,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    spacing: 16,
                                    children: [
                                      skip(
                                        'Previous',
                                        LucideIcons.skipBack,
                                        'prev',
                                        play * 0.72,
                                      ),
                                      SizedBox.square(
                                        dimension: play,
                                        child: CdjButton(
                                          label: playing ? 'Pause' : 'Play',
                                          colour: CdjButton.green,
                                          blink: !playing,
                                          onTap: () => session.send(
                                            const Media('playpause'),
                                          ),
                                          // both symbols, as printed on the deck
                                          child: const FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(LucideIcons.play),
                                                Icon(LucideIcons.pause),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      skip(
                                        'Next',
                                        LucideIcons.skipForward,
                                        'next',
                                        play * 0.72,
                                      ),
                                      // Only where the player can tell (on the Mac: Spotify once connected, Music, YouTube).
                                      if (m.liked case final liked?)
                                        _small(
                                          liked ? 'Remove from liked' : 'Like',
                                          LucideIcons.heart,
                                          liked ? C.accent : C.muted,
                                          () => session.send(MediaLike(!liked)),
                                        ),
                                      _small(
                                        words ? 'Hide lyrics' : 'Show lyrics',
                                        LucideIcons.micVocal,
                                        words ? C.accent : C.muted,
                                        () {
                                          session.store.showLyrics.value =
                                              !words;
                                          session.store.save();
                                        },
                                      ),
                                      _small(
                                        'Full screen lyrics',
                                        LucideIcons.maximize2,
                                        C.muted,
                                        () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute<void>(
                                              builder: (_) => LyricsScreen(
                                                session: session,
                                                fetch: fetch,
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                      ValueListenableBuilder(
                                        valueListenable: session.store.cassette,
                                        builder: (context, tape, _) => _small(
                                          tape
                                              ? 'Show the record'
                                              : 'Show the cassette',
                                          tape
                                              ? LucideIcons.disc3
                                              : LucideIcons.cassetteTape,
                                          C.muted,
                                          () {
                                            session.store.cassette.value =
                                                !tape;
                                            session.store.save();
                                          },
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 80,
                        child: VolumeSlider(session: session, vertical: true),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// Time gone, a glowing bar to seek with, and the time left.
class MediaProgress extends StatefulWidget {
  const MediaProgress({super.key, required this.session});
  final Session session;

  @override
  State<MediaProgress> createState() => _MediaProgressState();
}

class _MediaProgressState extends State<MediaProgress> {
  /// Where the finger is, or was until the laptop answers.
  double? _held;
  Timer? _letGo;
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (widget.session.media.value?.state == 'playing') setState(() {});
    });
    widget.session.media.addListener(_heard);
  }

  @override
  void dispose() {
    widget.session.media.removeListener(_heard);
    _tick.cancel();
    _letGo?.cancel();
    super.dispose();
  }

  void _heard() {
    // A finger still on the bar (no release timer yet) keeps its place.
    if (_letGo != null) _release();
    setState(() {});
  }

  void _release() {
    _letGo?.cancel();
    _letGo = null;
    _held = null;
  }

  void _seek(double to) {
    widget.session.send(MediaSeek(to));
    _letGo?.cancel();
    // An app that ignores the seek says nothing: show where it really is again.
    _letGo = Timer(const Duration(seconds: 3), () => setState(_release));
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.session.media.value;
    if (m == null) return const SizedBox.shrink();
    final known = m.duration > 0;
    final at = _held ?? positionNow(m, widget.session.mediaAge.elapsed);
    final style = mono(Theme.of(context).textTheme.bodyMedium!);
    // The times of something hours long shrink rather than squeeze the bar out.
    return LayoutBuilder(
      builder: (context, box) {
        Widget time(String text, TextStyle look) => ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth / 4),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text, style: look),
          ),
        );
        return Row(
          spacing: 8,
          children: [
            time(clock(at), style),
            Expanded(
              child: SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 16,
                  trackShape: const _Segments(),
                  thumbShape: const _Needle(),
                  overlayShape: SliderComponentShape.noOverlay,
                ),
                child: Slider(
                  key: const ValueKey('seek'),
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 8,
                  ),
                  max: known ? m.duration : 1,
                  value: known ? at.clamp(0, m.duration).toDouble() : 0,
                  onChangeStart: (_) {
                    buzz();
                    _release();
                  },
                  onChanged: known && m.canSeek
                      ? (v) => setState(() => _held = v)
                      : null,
                  onChangeEnd: _seek,
                ),
              ),
            ),
            time(
              known ? '-${clock(math.max(0, m.duration - at))}' : '--:--',
              style.copyWith(color: C.muted),
            ),
          ],
        );
      },
    );
  }
}

/// The track as a row of lit segments, like a deck's level display: bright up
/// to the playhead, dim after it.
class _Segments extends SliderTrackShape with BaseSliderTrackShape {
  const _Segments();

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required Offset thumbCenter,
    required TextDirection textDirection,
    Offset? secondaryOffset,
    bool isEnabled = false,
    bool isDiscrete = false,
    double additionalActiveTrackHeight = 0,
  }) {
    final track = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );
    const bar = 3.0, gap = 2.0;
    final count = ((track.width + gap) / (bar + gap)).floor();
    final lit = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFF1D4ED8), C.accent, Color(0xFF93E0FF)],
      ).createShader(track);
    final unlit = Paint()..color = C.edge.withValues(alpha: 0.45);
    for (var i = 0; i < count; i++) {
      final x = track.left + i * (bar + gap);
      // every eighth stands a little taller, as beat marks
      final h = i % 8 == 0 ? track.height : track.height * 0.7;
      final r = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, track.center.dy - h / 2, bar, h),
        const Radius.circular(1.5),
      );
      context.canvas.drawRRect(r, x + bar / 2 <= thumbCenter.dx ? lit : unlit);
    }
  }
}

/// The playhead: a thin white needle with a glow.
class _Needle extends SliderComponentShape {
  const _Needle();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(4, 28);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final h = 28 + 4 * activationAnimation.value;
    final needle = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: 3, height: h),
      const Radius.circular(1.5),
    );
    context.canvas.drawRRect(
      needle.inflate(2),
      Paint()
        ..color = C.accent.withValues(alpha: 0.7)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    context.canvas.drawRRect(needle, Paint()..color = const Color(0xFFFFFFFF));
  }
}

/// Nothing playing: the page stays, with a play button that starts the
/// computer's music (on a Mac, Spotify or Music, opened if need be).
class _Idle extends StatelessWidget {
  const _Idle({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 24,
      children: [
        Text(
          'Nothing is playing',
          style: Theme.of(
            context,
          ).textTheme.bodyLarge!.copyWith(color: C.muted),
        ),
        SizedBox.square(
          dimension: 76,
          child: CdjButton(
            label: 'Play',
            colour: CdjButton.green,
            onTap: () => session.send(const Media('playpause')),
            child: const Icon(LucideIcons.play),
          ),
        ),
      ],
    ),
  );
}
