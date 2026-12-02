import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'stats_parts.dart';
import 'tile.dart';

/// The laptop at a glance: six glass panels on one screen, no scrolling. Each
/// shows the one figure that matters large, and a line or two behind it. What it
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
          final panels = [
            _cpu(s, history),
            _gpu(s, sys, history),
            _fps(s, history, game?.state == 'started' ? game!.name : null),
            _memory(s, sys),
            _network(s),
            _laptop(sys),
          ];
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: LayoutBuilder(builder: (context, box) {
              final columns = box.maxWidth > box.maxHeight ? 3 : 2;
              // Drawn for a phone; a bigger screen shows the same thing, larger.
              final base = columns == 3 ? const Size(832, 336) : const Size(376, 560);
              final scale = math.max(1.0, math.min(box.maxWidth / base.width, box.maxHeight / base.height));
              return FittedBox(
                child: SizedBox.fromSize(
                  size: box.biggest / scale,
                  child: Column(spacing: 8, children: [
                    for (var row = 0; row < panels.length; row += columns)
                      Expanded(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          spacing: 8,
                          children: [for (final p in panels.sublist(row, row + columns)) Expanded(child: p)],
                        ),
                      ),
                  ]),
                ),
              );
            }),
          );
        },
      );

  Widget _cpu(Stats s, List<Stats> history) => Panel(
        caption: 'CPU',
        value: '${s.cpu.round()}%',
        aside: Temp(s.cpuTemp),
        child: History(values: [for (final h in history) h.cpu], color: C.accent, floor: 100),
      );

  Widget _gpu(Stats s, SystemStats sys, List<Stats> history) => Panel(
        caption: 'GPU',
        note: sys.gpuAsleep ? 'Asleep' : null,
        value: percent(s.gpu),
        aside: Temp(s.gpuTemp),
        child: Column(children: [
          Line('Memory', gigabytes(sys.gpuMemUsed, sys.gpuMemTotal)),
          Line('Power', sys.gpuPower == null ? dash : '${sys.gpuPower!.round()}${sys.gpuPowerLimit == null ? '' : ' / ${sys.gpuPowerLimit!.round()}'} W'),
          const SizedBox(height: 8),
          Expanded(child: History(values: [for (final h in history) h.gpu], color: C.violet, floor: 100)),
        ]),
      );

  Widget _fps(Stats s, List<Stats> history, String? game) {
    final fps = s.fps;
    return Panel(
      caption: 'FPS',
      note: game,
      value: fps == null ? dash : '${fps.round()}',
      child: Column(children: [
        Line('Frame time', fps == null || fps <= 0 ? dash : '${(1000 / fps).toStringAsFixed(1)} ms'),
        const SizedBox(height: 8),
        Expanded(child: History(values: [for (final h in history) h.fps], color: C.accent, floor: 60)),
      ]),
    );
  }

  Widget _memory(Stats s, SystemStats sys) {
    final ram = s.ramTotal == 0 ? null : s.ramUsed / s.ramTotal;
    return Panel(
      caption: 'MEMORY',
      value: percent(ram == null ? null : ram * 100),
      child: Shrink(children: [
        Line('RAM', gigabytes(s.ramUsed, s.ramTotal)),
        Bar(ram),
        const SizedBox(height: 8),
        if (sys.disks.isEmpty) const Line('Disk', dash),
        for (final d in sys.disks) ...[
          Line(d.name, '${(d.used / 1e9).round()} / ${(d.total / 1e9).round()} GB'),
          Bar(d.total == 0 ? null : d.used / d.total),
        ],
      ]),
    );
  }

  Widget _network(Stats s) => Panel(
        caption: 'NETWORK',
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _Rate('Down', s.down),
          const SizedBox(height: 8),
          _Rate('Up', s.up),
        ]),
      );

  Widget _laptop(SystemStats sys) {
    final b = sys.battery, minutes = b?.minutes, watts = b?.watts;
    final state = b == null ? dash : (b.charging ? 'Charging' : (b.plugged ? 'Plugged in' : 'On battery'));
    final left = minutes == null ? '' : ' · ${minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min'}';
    return Panel(
      caption: 'LAPTOP',
      value: percent(b?.percent),
      child: Shrink(children: [
        Bar(b == null ? null : b.percent / 100, color: b != null && !b.plugged && b.percent <= 20 ? C.watch : C.accent),
        const SizedBox(height: 8),
        Line(state, '${watts == null ? '' : '${watts > 0 ? '+' : ''}${watts.toStringAsFixed(1)} W'}$left'),
        for (final f in sys.fans) Line('${f.name} fan', '${f.rpm} rpm'),
      ]),
    );
  }
}

/// A network speed: the figure large, in megabits a second.
class _Rate extends StatelessWidget {
  const _Rate(this.label, this.bytesPerSecond);
  final String label;
  final double bytesPerSecond;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, spacing: 8, children: [
      Expanded(child: Text(label, style: t.bodySmall!.copyWith(color: C.muted))),
      Flexible(
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(megabits(bytesPerSecond), style: t.headlineSmall!.copyWith(fontWeight: FontWeight.w600, fontFeatures: tnum)),
        ),
      ),
      Text('Mb/s', style: t.bodySmall!.copyWith(color: C.muted)),
    ]);
  }
}
