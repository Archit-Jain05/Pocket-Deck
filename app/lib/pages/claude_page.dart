import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';
import 'widget_watch.dart';

/// Claude Code from the phone: a scrolling grid with a tile per saved session,
/// after a first tile that starts a new one. Tap a session to reopen it on the
/// laptop; one that's open there already is outlined, and tapping it brings its
/// terminal tab to the front, while its × ends it and closes the tab (the
/// conversation stays saved). Long press deletes one, after asking. Accounts
/// are switched on the AI limits page.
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
    _say(
      s.open
          ? 'Switching to ${s.name} on the laptop'
          : 'Opening ${s.name} on the laptop',
    );
  }

  /// Asks first: it stops Claude mid-answer if it's working.
  Future<void> _close(ClaudeSession s) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Close ${s.name}?'),
        content: const Text(
          'Claude Code stops on the laptop, even mid-answer, and its terminal tab closes. The conversation is kept, so you can open it again.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Close it'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    session.send(ClaudeClose(s.id));
    _say('Closing ${s.name} on the laptop');
  }

  /// The first tile: a new session where the laptop last worked.
  /// Long press: delete the conversation, after asking. It goes to the laptop's Recycle Bin.
  Future<void> _delete(ClaudeSession s) async {
    if (s.open) {
      _say('${s.name} is open on the laptop: close it first');
      return;
    }
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Delete ${s.name}?'),
        content: const Text(
          'The conversation is removed from Claude Code. It goes to the laptop\u2019s Recycle Bin, so you can restore it from there.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    session.send(ClaudeDelete(s.id));
    _say('Deleting ${s.name} on the laptop');
  }

  void _newAnywhere() {
    session.send(const ClaudeStart(''));
    _say('Starting a new session on the laptop');
  }

  Widget _sessions() => ValueListenableBuilder(
    valueListenable: session.widgets.claude,
    builder: (context, state, _) {
      if (state == null) return const EmptyNote('Waiting for the laptop…');
      final all = state.sessions;
      return LayoutBuilder(
        builder: (context, box) {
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
            itemCount: all.length + 1,
            itemBuilder: (context, i) {
              if (i == 0) {
                return DeckTile(
                  key: const ValueKey('new-session'),
                  icon: const Icon(LucideIcons.plus, size: 32, color: C.accent),
                  label: 'New session',
                  onTap: _newAnywhere,
                );
              }
              final s = all[i - 1];
              return DeckTile(
                key: ValueKey(s.id),
                icon: Icon(
                  s.open
                      ? LucideIcons.squareTerminal
                      : LucideIcons.messageSquare,
                  size: 32,
                  color: C.accent,
                ),
                label: s.name,
                active: s.open,
                onTap: () => _resume(s),
                onLongPress: () => _delete(s),
                onClose: s.open ? () => _close(s) : null,
                closeTooltip: 'Close ${s.name}',
              );
            },
          );
        },
      );
    },
  );

  @override
  Widget build(BuildContext context) =>
      WidgetWatch(session: session, kind: 'claude', child: _sessions());
}
