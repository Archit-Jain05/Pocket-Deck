import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';
import 'widget_watch.dart';

/// Claude Code from the phone: the cswap accounts along the top (tap one to
/// switch to it), and a tile per project folder (tap: a new session there on
/// the laptop; the corner button continues its last chat).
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

  void _start(ClaudeProject p, {bool resume = false}) {
    session.send(ClaudeStart(p.id, resume: resume));
    _say('Opening Claude Code in ${p.name} on the laptop');
  }

  Future<void> _switch(AiAccount a) async {
    buzz();
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Switch to ${a.name}?'),
        content: const Text('New and running Claude Code sessions on the laptop will use this account.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Switch')),
        ],
      ),
    );
    if (yes != true || !mounted) return;
    session.send(ClaudeSwitch(a.number));
    _say('Switching to ${a.name}…');
  }

  Widget _accounts() => ValueListenableBuilder(
        valueListenable: session.widgets.ai,
        builder: (context, limits, _) {
          if (limits == null) return const EmptyNote('Reading accounts…');
          if (!limits.available || limits.accounts.isEmpty) return const EmptyNote('No cswap accounts on the laptop');
          return Row(spacing: 8, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final a in limits.accounts) Expanded(child: _Account(account: a, onTap: a.active ? null : () => _switch(a))),
          ]);
        },
      );

  Widget _projects() => ValueListenableBuilder(
        valueListenable: session.widgets.claude,
        builder: (context, state, _) {
          if (state == null) return const EmptyNote('Waiting for the laptop…');
          if (state.projects.isEmpty) {
            return const EmptyNote('No Claude Code projects yet. Add folders to ClaudeProjects in Desk’s settings.');
          }
          return DeckGrid(children: [
            for (final p in state.projects)
              Stack(key: ValueKey(p.id), fit: StackFit.expand, children: [
                DeckTile(icon: const Icon(LucideIcons.folderCode, size: 32, color: C.accent), label: p.name, onTap: () => _start(p)),
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    tooltip: 'Continue the last chat in ${p.name}',
                    icon: const Icon(LucideIcons.history, size: 18, color: C.muted),
                    onPressed: () {
                      buzz();
                      _start(p, resume: true);
                    },
                  ),
                ),
              ]),
          ]);
        },
      );

  @override
  Widget build(BuildContext context) => WidgetWatch(
        session: session,
        kind: 'ai',
        child: WidgetWatch(
          session: session,
          kind: 'claude',
          child: Column(children: [
            Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 0), child: SizedBox(height: 64, child: _accounts())),
            Expanded(child: _projects()),
          ]),
        ),
      );
}

class _Account extends StatelessWidget {
  const _Account({required this.account, required this.onTap});
  final AiAccount account;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    String pct(AiWindow? w) => w == null ? '–' : '${w.pct.round()}%';
    return Semantics(
      button: onTap != null,
      selected: account.active,
      child: Glass(
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: account.active ? Border.all(color: C.accent, width: 2) : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(spacing: 8, children: [
                    if (account.active) const Icon(LucideIcons.circleCheck, size: 16, color: C.accent),
                    Expanded(child: Text(account.name, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ]),
                  Text('5h ${pct(account.fiveHour)} · week ${pct(account.week)}', style: mono(t.bodySmall!).copyWith(color: C.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
