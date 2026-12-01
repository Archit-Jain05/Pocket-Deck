import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';
import 'widget_watch.dart';

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Blue below 60%, amber from there, turning red over 85–100% (as the desktop widget).
Color usageColor(double pct) => pct < 60 ? C.accent : Color.lerp(C.watch, C.error, ((pct - 85) / 15).clamp(0, 1))!;

String _countdown(Duration left) {
  if (left.inDays > 0) return '${left.inDays}d ${left.inHours % 24}h';
  if (left.inHours > 0) return '${left.inHours}h ${left.inMinutes % 60}m';
  return '${left.inMinutes}m';
}

/// "06:19" if it's today, otherwise "Mon 05:30".
String _clock(DateTime at, DateTime now) {
  final time = '${'${at.hour}'.padLeft(2, '0')}:${'${at.minute}'.padLeft(2, '0')}';
  return DateUtils.isSameDay(at, now) ? time : '${_days[at.weekday - 1]} $time';
}

/// One row per Claude account: how much of the 5-hour and weekly limits is
/// used, and when each resets. A tap on another account switches cswap to it.
/// Fits one screen: no scrolling.
class AiLimitsPage extends StatefulWidget {
  const AiLimitsPage({super.key, required this.session, this.now = DateTime.now});
  final Session session;
  final DateTime Function() now;

  @override
  State<AiLimitsPage> createState() => _AiLimitsPageState();
}

class _AiLimitsPageState extends State<AiLimitsPage> {
  late final Timer _tick; // keeps the countdowns moving

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 30), (_) => setState(() {}));
    widget.session.widgets.error.addListener(_onError);
  }

  void _onError() {
    if (widget.session.widgets.error.value case final e?) _say(e.message);
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _switch(AiAccount a) async {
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
    widget.session.send(ClaudeSwitch(a.number));
    _say('Switching to ${a.name}…');
  }

  @override
  void dispose() {
    _tick.cancel();
    widget.session.widgets.error.removeListener(_onError);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => WidgetWatch(
        session: widget.session,
        kind: 'ai',
        child: ValueListenableBuilder(
          valueListenable: widget.session.widgets.ai,
          builder: (context, limits, _) {
            if (limits == null) return const EmptyNote('Waiting for the laptop…');
            if (!limits.available) return const EmptyNote("The laptop couldn't read AI limits (cswap).");
            if (limits.accounts.isEmpty) return const EmptyNote('No accounts in cswap');
            final now = widget.now();
            return Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Column(spacing: 8, children: [
                for (final a in limits.accounts) Expanded(child: _Account(account: a, now: now, onTap: a.active ? null : () => _switch(a))),
              ]),
            );
          },
        ),
      );
}

class _Account extends StatelessWidget {
  const _Account({required this.account, required this.now, required this.onTap});
  final AiAccount account;
  final DateTime now;
  final VoidCallback? onTap; // null for the one in use

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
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
                child: Row(spacing: 24, children: [
                  Expanded(
                    flex: 2,
                    child: Row(spacing: 8, children: [
                      account.active
                          ? Semantics(label: 'Active account', child: const Icon(LucideIcons.circleCheck, size: 16, color: C.accent))
                          : const Icon(LucideIcons.arrowLeftRight, size: 16, color: C.muted),
                      Expanded(child: Text(account.name, style: t.titleMedium, maxLines: 1, overflow: TextOverflow.ellipsis)),
                    ]),
                  ),
                  Expanded(flex: 3, child: _Meter(caption: '5-hour', window: account.fiveHour, now: now)),
                  Expanded(flex: 3, child: _Meter(caption: 'Week', window: account.week, now: now)),
                ]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Meter extends StatelessWidget {
  const _Meter({required this.caption, required this.window, required this.now});
  final String caption;
  final AiWindow? window;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final resets = window?.resetsAt;
    final at = resets == null ? null : DateTime.fromMillisecondsSinceEpoch(resets * 1000);
    // A window that has rolled over since it was read is empty.
    final over = at != null && !at.isAfter(now);
    final pct = window == null ? null : (over ? 0.0 : window!.pct);
    final when = at == null || over ? '—' : '${_countdown(at.difference(now))} · ${_clock(at, now)}';
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 240,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Text(caption, style: t.labelLarge!.copyWith(color: C.muted)),
            const Spacer(),
            Text(pct == null ? '—' : '${pct.round()}%', style: t.titleLarge!.copyWith(fontWeight: FontWeight.w600, fontFeatures: tnum)),
          ]),
          LinearProgressIndicator(
            value: (pct ?? 0).clamp(0, 100) / 100,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            color: usageColor(pct ?? 0),
            backgroundColor: C.edge.withValues(alpha: 0.4),
          ),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerRight, child: Text(when, style: t.bodySmall!.copyWith(color: C.muted, fontFeatures: tnum))),
        ]),
      ),
    );
  }
}
