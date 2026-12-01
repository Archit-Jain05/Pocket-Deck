import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';
import 'widget_watch.dart';

/// Claude Code from the phone: a scrolling grid with a tile per saved session
/// (tap: reopen it on the laptop; the corner button starts a new one in the
/// same folder). Accounts are switched on the AI limits page.
class ClaudePage extends StatefulWidget {
  const ClaudePage({super.key, required this.session});
  final Session session;

  @override
  State<ClaudePage> createState() => _ClaudePageState();
}

class _ClaudePageState extends State<ClaudePage> {
  Session get session => widget.session;

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  void _onError() {
    if (session.widgets.error.value case final e?) _say(e.message);
  }

  @override
  void initState() {
    super.initState();
    session.widgets.error.addListener(_onError);
  }

  @override
  void dispose() {
    session.widgets.error.removeListener(_onError);
    super.dispose();
  }

  void _resume(ClaudeSession s) {
    session.send(ClaudeStart(s.id, resume: true));
    _say('Opening ${s.name} on the laptop');
  }

  void _new(ClaudeSession s) {
    session.send(ClaudeStart(s.id));
    _say('Starting a new session on the laptop');
  }

  Widget _sessions() => ValueListenableBuilder(
        valueListenable: session.widgets.claude,
        builder: (context, state, _) {
          if (state == null) return const EmptyNote('Waiting for the laptop…');
          final all = state.sessions;
          if (all.isEmpty) return const EmptyNote('No Claude Code sessions on the laptop yet');
          return LayoutBuilder(builder: (context, box) {
            const gap = DeckGrid.gap;
            // Two rows fill the page, as on the deck; the rest scroll.
            final height = (box.maxHeight - 8 - gap - 16) / DeckGrid.rows;
            return GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: DeckGrid.columns,
                mainAxisSpacing: gap,
                crossAxisSpacing: gap,
                mainAxisExtent: height,
              ),
              itemCount: all.length,
              itemBuilder: (context, i) {
                final s = all[i];
                return Stack(key: ValueKey(s.id), fit: StackFit.expand, children: [
                  DeckTile(icon: const Icon(LucideIcons.messageSquare, size: 32, color: C.accent), label: s.name, onTap: () => _resume(s)),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: IconButton(
                      tooltip: 'New session in the same folder as ${s.name}',
                      icon: const Icon(LucideIcons.plus, size: 18, color: C.muted),
                      onPressed: () => _new(s),
                    ),
                  ),
                ]);
              },
            );
          });
        },
      );

  @override
  Widget build(BuildContext context) => WidgetWatch(session: session, kind: 'claude', child: _sessions());
}
