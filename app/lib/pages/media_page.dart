import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../session.dart';
import 'custom_page.dart';
import 'tile.dart';
import 'turntable.dart';

/// What's playing on the laptop, as the desktop's turntable card, with the
/// laptop's volume beside it. Fits one screen.
class MediaPage extends StatelessWidget {
  const MediaPage({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: session.media,
        builder: (context, m, _) {
          if (m == null || (m.state == 'stopped' && m.title.isEmpty)) return const EmptyNote('Nothing is playing');
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: LayoutBuilder(builder: (context, box) {
              final side = math.min(box.maxHeight, box.maxWidth * 0.6);
              // The card in the middle; equal room either side, the volume on the right.
              return Row(spacing: 16, children: [
                const Expanded(child: SizedBox.shrink()),
                SizedBox.square(dimension: side, child: Turntable(session: session, media: m)),
                Expanded(
                  child: Align(
                    alignment: Alignment.bottomRight,
                    child: SizedBox(width: 224, height: 112, child: VolumeSlider(session: session)),
                  ),
                ),
              ]);
            }),
          );
        },
      );
}
