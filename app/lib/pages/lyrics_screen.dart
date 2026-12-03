import 'package:flutter/material.dart';

import '../look/look.dart';
import '../session.dart';
import '../weather.dart' show Fetch;
import 'lyrics_view.dart';

/// Nothing but the words, full screen, with the song named small in the top
/// corner. A tap (or the back gesture) returns to Now playing.
class LyricsScreen extends StatefulWidget {
  const LyricsScreen({super.key, required this.session, required this.fetch});
  final Session session;
  final Fetch fetch;

  @override
  State<LyricsScreen> createState() => _LyricsScreenState();
}

class _LyricsScreenState extends State<LyricsScreen> {
  @override
  void initState() {
    super.initState();
    // After this frame: the screen guard listens, and mustn't rebuild mid-build.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.session.lyricsOnScreen.value = true;
    });
  }

  @override
  void dispose() {
    final showing = widget.session.lyricsOnScreen;
    WidgetsBinding.instance.addPostFrameCallback((_) => showing.value = false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: const Color(0xFF000000),
      body: Semantics(
        label: 'Full screen lyrics. Tap a line to play from there, or beside the words to go back',
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => Navigator.pop(context),
          child: ValueListenableBuilder(
            valueListenable: widget.session.media,
            builder: (context, m, _) {
              if (m == null || m.title.isEmpty) return Center(child: Text('Nothing is playing', style: t.bodyLarge!.copyWith(color: C.muted)));
              return Stack(fit: StackFit.expand, children: [
                if (m.art != null) LyricsBackdrop(key: ValueKey(m.art), session: widget.session, art: m.art!),
                SafeArea(
                  child: Stack(children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(48, 56, 48, 16),
                        child: LyricsView(session: widget.session, media: m, fetch: widget.fetch),
                      ),
                    ),
                    Positioned(
                      left: 24,
                      top: 16,
                      right: 24,
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(m.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.titleSmall!.copyWith(fontSize: 14, color: const Color(0xCCFFFFFF))),
                        Text(m.artist, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.bodySmall!.copyWith(color: C.muted)),
                      ]),
                    ),
                  ]),
                ),
              ]);
            },
          ),
        ),
      ),
    );
  }
}
