import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';
import 'widget_watch.dart';

/// The laptop's GitHub account: a year of contributions on top, and below,
/// scrolling, a tile per repository (tap: its page in the laptop's browser).
class GitHubPage extends StatefulWidget {
  const GitHubPage({super.key, required this.session, this.now = DateTime.now});
  final Session session;
  final DateTime Function() now;

  @override
  State<GitHubPage> createState() => _GitHubPageState();
}

class _GitHubPageState extends State<GitHubPage> {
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

  void _open(GitHubRepo r) {
    session.send(RepoOpen(r.id));
    _say('Opening ${r.name} on the laptop');
  }

  @override
  Widget build(BuildContext context) => WidgetWatch(
        session: session,
        kind: 'github',
        child: ValueListenableBuilder(
          valueListenable: session.widgets.github,
          builder: (context, state, _) {
            if (state == null) return const EmptyNote('Waiting for the laptop…');
            if (!state.available) return const EmptyNote('The laptop couldn’t read GitHub. Run “gh auth login” on it once.');
            final t = Theme.of(context).textTheme;
            return LayoutBuilder(builder: (context, box) {
              // The graph takes about two fifths of the height; the rest scrolls.
              final graph = (box.maxHeight * 0.42).clamp(104.0, 240.0);
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Glass(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Row(spacing: 8, children: [
                          Flexible(child: Text(state.login, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
                          Expanded(child: Text('${state.total} contributions in the last year', style: t.bodySmall!.copyWith(color: C.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
                          Text('${state.repoCount} repos · ${state.followers} followers', style: t.bodySmall!.copyWith(color: C.muted), maxLines: 1),
                        ]),
                        const SizedBox(height: 8),
                        SizedBox(height: graph - 48, child: ContributionGraph(from: state.from, weeks: state.weeks, total: state.total)),
                      ]),
                    ),
                  ),
                ),
                Expanded(child: _repos(state.repos)),
              ]);
            });
          },
        ),
      );

  Widget _repos(List<GitHubRepo> repos) {
    if (repos.isEmpty) return const EmptyNote('No repositories yet');
    const gap = DeckGrid.gap;
    return LayoutBuilder(
      builder: (context, box) => GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: box.maxWidth >= 600 ? 4 : 3,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          mainAxisExtent: 72,
        ),
        itemCount: repos.length,
        itemBuilder: (context, i) => _Repo(repo: repos[i], now: widget.now(), onTap: () => _open(repos[i])),
      ),
    );
  }
}

/// "today", "yesterday", "5 days ago", "3 months ago".
String _ago(int seconds, DateTime now) {
  final days = now.difference(DateTime.fromMillisecondsSinceEpoch(seconds * 1000, isUtc: true)).inDays;
  if (days < 1) return 'today';
  if (days == 1) return 'yesterday';
  if (days < 60) return '$days days ago';
  if (days < 730) return '${days ~/ 30} months ago';
  return '${days ~/ 365} years ago';
}

/// GitHub's "#00B4AB".
Color? _hex(String? text) {
  final value = text == null || text.length != 7 ? null : int.tryParse(text.substring(1), radix: 16);
  return value == null ? null : Color(0xFF000000 | value);
}

class _Repo extends StatelessWidget {
  const _Repo({required this.repo, required this.now, required this.onTap});
  final GitHubRepo repo;
  final DateTime now;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final small = t.bodySmall!.copyWith(color: C.muted);
    final about = [?repo.language, if (repo.pushedAt case final at?) _ago(at, now)].join(' · ');
    return Semantics(
      button: true,
      child: Glass(
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(spacing: 8, children: [
                  Icon(repo.private ? LucideIcons.lock : LucideIcons.folderGit2, size: 16, color: C.accent, semanticLabel: repo.private ? 'Private' : null),
                  Expanded(child: Text(repo.name, style: t.titleSmall, maxLines: 1, overflow: TextOverflow.ellipsis)),
                  if (repo.stars > 0) ...[const Icon(LucideIcons.star, size: 16, color: C.muted), Text('${repo.stars}', style: small)],
                ]),
                const SizedBox(height: 8),
                Row(spacing: 8, children: [
                  if (_hex(repo.color) case final colour?) DecoratedBox(decoration: BoxDecoration(color: colour, shape: BoxShape.circle), child: const SizedBox.square(dimension: 8)),
                  Expanded(child: Text(about, style: small, maxLines: 1, overflow: TextOverflow.ellipsis)),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// GitHub's calendar: a column a week, Sunday at the top, darker to brighter
/// green by how much was done, with the months named above.
class ContributionGraph extends StatelessWidget {
  const ContributionGraph({super.key, required this.from, required this.weeks, required this.total});
  final String from; // the first day shown, yyyy-mm-dd
  final List<String> weeks;
  final int total;

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  @override
  Widget build(BuildContext context) {
    final start = DateTime.tryParse(from);
    return Semantics(
      label: '$total contributions in the last year',
      child: LayoutBuilder(builder: (context, box) {
        const labels = 16.0, between = 2.0;
        final columns = weeks.isEmpty ? 1 : weeks.length;
        // Square cells, as large as both the width and the height allow.
        final cell = [(box.maxWidth - between * (columns - 1)) / columns, (box.maxHeight - labels - between * 6) / 7].reduce((a, b) => a < b ? a : b).clamp(1.0, 32.0);
        final step = cell + between;
        final width = step * columns - between;
        // A month is named over the first week that starts in it.
        final names = <Widget>[];
        var named = -4;
        if (start != null) {
          final sunday = DateTime.utc(start.year, start.month, start.day - start.weekday % 7);
          for (var i = 1; i < columns; i++) {
            final week = sunday.add(Duration(days: 7 * i));
            if (week.month == week.subtract(const Duration(days: 7)).month || i - named < 3 || i * step + 24 > width) continue;
            named = i;
            names.add(Positioned(left: i * step, top: 0, child: Text(_months[week.month - 1], textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 10, color: C.muted))));
          }
        }
        return Center(
          child: SizedBox(
            width: width,
            height: labels + step * 7 - between,
            child: Stack(children: [
              ...names,
              Positioned.fill(top: labels, child: CustomPaint(painter: _Cells(weeks, step, cell))),
            ]),
          ),
        );
      }),
    );
  }
}

class _Cells extends CustomPainter {
  const _Cells(this.weeks, this.step, this.cell);
  final List<String> weeks;
  final double step, cell;

  // GitHub's dark greens; an empty day is a faint square.
  static const _shades = [Color(0x1FFFFFFF), Color(0xFF0E4429), Color(0xFF006D32), Color(0xFF26A641), Color(0xFF39D353)];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint();
    for (var x = 0; x < weeks.length; x++) {
      for (var y = 0; y < weeks[x].length && y < 7; y++) {
        final level = weeks[x].codeUnitAt(y) - 48; // '.' falls outside 0..4
        if (level < 0 || level > 4) continue;
        paint.color = _shades[level];
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x * step, y * step, cell, cell), Radius.circular(cell * 0.22)), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Cells old) => old.weeks != weeks || old.step != step;
}
