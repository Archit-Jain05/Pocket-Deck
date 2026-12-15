import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../edit/account_page.dart';
import '../look/look.dart';
import '../session.dart';
import '../sync.dart';

/// The Cat Hop leaderboard. Signed out it offers the account; signed in it lists the best
/// scores, and with the server unreachable the list is simply blank.
Future<void> showLeaderboard(BuildContext context, Session session) => showDialog<void>(context: context, builder: (_) => _Leaderboard(session.sync));

class _Leaderboard extends StatelessWidget {
  const _Leaderboard(this.sync);
  final Sync sync;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return AlertDialog(
      scrollable: true,
      title: Row(spacing: 8, children: [const Icon(LucideIcons.trophy, color: C.watch), Text('Leaderboard', style: t.titleLarge)]),
      content: SizedBox(
        width: 320,
        child: !sync.signedIn
            ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                const Text('Sign in to share your best score and see how you rank.', style: TextStyle(color: C.muted)),
                FilledButton(
                  onPressed: () {
                    final nav = Navigator.of(context);
                    nav.pop();
                    nav.push(MaterialPageRoute<void>(builder: (_) => AccountPage(sync: sync)));
                  },
                  child: const Text('Sign in or create account'),
                ),
              ])
            : FutureBuilder<Leaderboard?>(
                future: sync.leaderboard(),
                builder: (context, snap) {
                  if (snap.connectionState != ConnectionState.done) return const Center(heightFactor: 2, child: SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)));
                  final board = snap.data;
                  if (board == null) return const SizedBox(height: 48); // the server can't be reached: blank
                  Widget row(String place, String name, int score, bool me, {String? medal}) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        decoration: BoxDecoration(color: me ? C.accent.withValues(alpha: 0.18) : null, borderRadius: BorderRadius.circular(8)),
                        child: Row(spacing: 8, children: [
                          SizedBox(width: 40, child: medal != null ? Image.asset('assets/game/badge_$medal.png', height: 32, semanticLabel: '$place place') : Text(place, style: mono(t.bodyMedium!).copyWith(color: C.muted))),
                          Expanded(child: Text(name, overflow: TextOverflow.ellipsis, style: t.bodyLarge!.copyWith(fontWeight: me ? FontWeight.w700 : null))),
                          Text('$score', style: mono(t.bodyLarge!)),
                        ]),
                      );
                  return Column(mainAxisSize: MainAxisSize.min, children: [
                    for (final (i, r) in board.top.indexed) row(i == 0 ? '1st' : i == 1 ? '2nd' : i == 2 ? '3rd' : '#${i + 1}', r.name, r.score, r.me, medal: i < 3 ? const ['gold', 'silver', 'bronze'][i] : null),
                    if (board.rank != null && board.rank! > board.top.length) ...[
                      const Divider(),
                      row('#${board.rank}', sync.store.syncName ?? 'You', board.score ?? 0, true),
                    ],
                  ]);
                },
              ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}
