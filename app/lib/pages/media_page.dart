import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../playback.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'custom_page.dart';
import 'tile.dart';

/// What's playing on the laptop: artwork, track and app, progress to seek,
/// previous, play/pause and next, and the volume. Fits one screen.
class MediaPage extends StatelessWidget {
  const MediaPage({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: session.media,
        builder: (context, m, _) {
          if (m == null || (m.state == 'stopped' && m.title.isEmpty)) return const EmptyNote('Nothing is playing');
          final t = Theme.of(context).textTheme;
          final playing = m.state == 'playing';
          Widget button(IconData icon, String label, String op) => Expanded(
                child: DeckTile(icon: Icon(icon, size: 32, color: C.accent), label: label, showLabel: false, onTap: () => session.send(Media(op))),
              );
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: LayoutBuilder(builder: (context, box) {
              final side = math.min(box.maxHeight, box.maxWidth * 0.4);
              return Row(spacing: 16, children: [
                SizedBox.square(dimension: side, child: _Art(key: ValueKey(m.art), session: session, artKey: m.art)),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                        Text(m.app, style: tag(t), maxLines: 1, overflow: TextOverflow.ellipsis),
                        const SizedBox(height: 8),
                        // The title gives way first on a short screen.
                        Flexible(child: Text(m.title, style: t.headlineSmall, maxLines: 2, overflow: TextOverflow.ellipsis)),
                        Text(m.artist, style: t.titleMedium!.copyWith(color: C.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                      ]),
                    ),
                    _Progress(session: session),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 112,
                      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
                        button(LucideIcons.skipBack, 'Previous', 'prev'),
                        button(playing ? LucideIcons.pause : LucideIcons.play, playing ? 'Pause' : 'Play', 'playpause'),
                        button(LucideIcons.skipForward, 'Next', 'next'),
                        Expanded(flex: 3, child: VolumeSlider(session: session)),
                      ]),
                    ),
                  ]),
                ),
              ]);
            }),
          );
        },
      );
}

/// The track's artwork (a note until, or unless, it arrives).
class _Art extends StatefulWidget {
  const _Art({super.key, required this.session, required this.artKey});
  final Session session;
  final String? artKey;

  @override
  State<_Art> createState() => _ArtState();
}

class _ArtState extends State<_Art> {
  late final art = widget.artKey == null ? null : widget.session.icon(widget.artKey!);

  @override
  Widget build(BuildContext context) => Glass(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: FutureBuilder(
            future: art,
            builder: (context, snap) => snap.data == null
                ? const Center(child: Icon(LucideIcons.music, size: 64, color: C.muted))
                : ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.memory(snap.data!, width: double.infinity, height: double.infinity, fit: BoxFit.contain, filterQuality: FilterQuality.medium, gaplessPlayback: true),
                  ),
          ),
        ),
      );
}

/// Time gone, a bar to seek with, and the track's length.
class _Progress extends StatefulWidget {
  const _Progress({required this.session});
  final Session session;

  @override
  State<_Progress> createState() => _ProgressState();
}

class _ProgressState extends State<_Progress> {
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
    return Row(spacing: 8, children: [
      Text(clock(at), style: style),
      Expanded(
        child: Slider(
          key: const ValueKey('seek'),
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          max: known ? m.duration : 1,
          value: known ? at.clamp(0, m.duration).toDouble() : 0,
          onChangeStart: (_) {
            buzz();
            _release();
          },
          onChanged: known && m.canSeek ? (v) => setState(() => _held = v) : null,
          onChangeEnd: _seek,
        ),
      ),
      Text(known ? clock(m.duration) : '--:--', style: style),
    ]);
  }
}
