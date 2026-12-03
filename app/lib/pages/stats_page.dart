import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'stats_parts.dart';
import 'tile.dart';

/// The laptop at a glance, as one readout with no cards: the frame rate large
/// on the left with its last minute running beneath, and on the right a ledger
/// of rows (CPU, GPU, memory, network, laptop) divided by hairlines. What it
/// can't read shows a dash.
class StatsPage extends StatelessWidget {
  const StatsPage({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([session.stats, session.system, session.game]),
        builder: (context, _) {
          final s = session.stats.value;
          if (s == null) return const EmptyNote('Waiting for the laptop…');
          final sys = session.system.value ?? const SystemStats();
          final game = session.game.value;
          final history = session.statsHistory;
          final hero = _Hero(fps: s.fps, game: game?.state == 'started' ? game!.name : null, history: [for (final h in history) h.fps]);
          final rows = [_cpu(s, history), _gpu(s, sys, history), _memory(s, sys), _network(s), _laptop(sys)];
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth > box.maxHeight;
              // Drawn for a phone; a bigger screen shows the same thing, larger.
              final base = wide ? const Size(832, 336) : const Size(376, 560);
              final scale = math.max(1.0, math.min(box.maxWidth / base.width, box.maxHeight / base.height));
              final ledger = Column(children: [for (final r in rows) Expanded(child: r)]);
              return FittedBox(
                child: SizedBox.fromSize(
                  size: box.biggest / scale,
                  child: wide
                      ? Row(spacing: 28, children: [Expanded(flex: 5, child: hero), Expanded(flex: 6, child: ledger)])
                      : Column(spacing: 8, children: [Expanded(flex: 2, child: hero), Expanded(flex: 3, child: ledger)]),
                ),
              );
            }),
          );
        },
      );

  Widget _cpu(Stats s, List<Stats> history) =>
      _Row('CPU', '${s.cpu.round()}%', side: Temp(s.cpuTemp), trace: History(values: [for (final h in history) h.cpu], color: C.accent, floor: 100));

  Widget _gpu(Stats s, SystemStats sys, List<Stats> history) {
    final power = sys.gpuPower == null ? null : '${sys.gpuPower!.round()}${sys.gpuPowerLimit == null ? '' : ' / ${sys.gpuPowerLimit!.round()}'} W';
    return _Row(
      'GPU',
      percent(s.gpu),
      detail: [if (sys.gpuAsleep) 'Asleep', gigabytes(sys.gpuMemUsed, sys.gpuMemTotal), ?power].join(' · '),
      side: Temp(s.gpuTemp),
      trace: History(values: [for (final h in history) h.gpu], color: C.violet, floor: 100),
    );
  }

  Widget _memory(Stats s, SystemStats sys) {
    final ram = s.ramTotal == 0 ? null : s.ramUsed / s.ramTotal;
    final disks = [for (final d in sys.disks) '${d.name} ${(d.used / 1e9).round()} / ${(d.total / 1e9).round()} GB'];
    return _Row('MEMORY', percent(ram == null ? null : ram * 100), detail: [gigabytes(s.ramUsed, s.ramTotal), ...disks].join(' · '), trace: Bar(ram));
  }

  Widget _network(Stats s) => _Row('NETWORK', megabits(s.down), detail: 'Down · Up ${megabits(s.up)} Mb/s');

  Widget _laptop(SystemStats sys) {
    final b = sys.battery, minutes = b?.minutes, watts = b?.watts;
    final state = b == null ? dash : (b.charging ? 'Charging' : (b.plugged ? 'Plugged in' : 'On battery'));
    final left = minutes == null ? '' : ' · ${minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min'}';
    final fans = [for (final f in sys.fans) '${f.name} fan ${f.rpm} rpm'];
    return _Row(
      'LAPTOP',
      percent(b?.percent),
      detail: ['$state${watts == null ? '' : ' · ${watts > 0 ? '+' : ''}${watts.toStringAsFixed(1)} W'}$left', ...fans].join(' · '),
      trace: Bar(b == null ? null : b.percent / 100, color: b != null && !b.plugged && b.percent <= 20 ? C.watch : C.accent),
      last: true,
    );
  }
}

/// The frame rate: large, the game beside it, the last minute below.
class _Hero extends StatelessWidget {
  const _Hero({required this.fps, required this.game, required this.history});
  final double? fps;
  final String? game;
  final List<double?> history;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final fps = this.fps;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(spacing: 8, children: [
        Text('FPS', style: tag(t)),
        Expanded(child: Text(game ?? '', style: t.labelMedium!.copyWith(color: C.accent), maxLines: 1, overflow: TextOverflow.ellipsis)),
      ]),
      if (fps == null)
        Expanded(child: Center(child: Text('No game running', style: t.titleMedium!.copyWith(color: C.muted))))
      else ...[
        Expanded(
          flex: 3,
          child: FittedBox(
            alignment: Alignment.centerLeft,
            fit: BoxFit.scaleDown,
            child: Text('${fps.round()}', style: mono(t.displayLarge!).copyWith(fontSize: 128, height: 1.1)),
          ),
        ),
        Text(fps <= 0 ? dash : '${(1000 / fps).toStringAsFixed(1)} ms', style: t.bodyMedium!.copyWith(color: C.muted, fontFeatures: tnum)),
        const SizedBox(height: 8),
        Expanded(flex: 2, child: History(values: history, color: C.accent, floor: 60)),
      ],
    ]);
  }
}

/// One line of the ledger: a name, its figure large, a line of detail and a
/// trace of it, and a temperature at the end.
class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.detail, this.trace, this.side, this.last = false});
  final String label, value;
  final String? detail;
  final Widget? trace, side;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(border: last ? null : const Border(bottom: BorderSide(color: C.line))),
      child: Row(spacing: 12, children: [
        SizedBox(width: 64, child: Text(label, style: tag(t), maxLines: 1)),
        SizedBox(
          width: 92,
          child: FittedBox(alignment: Alignment.centerLeft, fit: BoxFit.scaleDown, child: Text(value, style: mono(t.headlineMedium!).copyWith(fontSize: 30))),
        ),
        Expanded(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (detail != null && detail!.isNotEmpty)
              FittedBox(
                alignment: Alignment.centerLeft,
                fit: BoxFit.scaleDown,
                child: Text(detail!, style: t.bodySmall!.copyWith(color: C.muted, fontFeatures: tnum), maxLines: 1),
              ),
            if (trace != null) SizedBox(height: trace is Bar ? 8 : 24, child: trace),
          ]),
        ),
        ?side,
      ]),
    );
  }
}
