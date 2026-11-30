import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'stats_parts.dart';
import 'tile.dart';

/// Every figure the laptop has, in eight glass panels on one screen: no
/// scrolling. What it can't read shows a dash.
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
            _cpu(s, sys, history),
            _gpu(s, sys, history),
            _memory(s, sys),
            _fps(s, sys, history, game?.state == 'started' ? game!.name : null),
            _disks(sys),
            _network(s, sys),
            _sensors(sys),
            _battery(sys.battery),
          ];
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: LayoutBuilder(builder: (context, box) {
              final columns = box.maxWidth > box.maxHeight ? 4 : 2;
              // Drawn for a phone; a bigger screen shows the same thing, larger.
              final base = columns == 4 ? const Size(832, 336) : const Size(376, 680);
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

  Widget _cpu(Stats s, SystemStats sys, List<Stats> history) => Panel(
        caption: 'CPU',
        value: '${s.cpu.round()}%',
        aside: Temp(s.cpuTemp),
        child: Column(children: [
          Line('Clock', sys.cpuClock == null ? dash : '${(sys.cpuClock! / 1000).toStringAsFixed(2)} GHz'),
          const SizedBox(height: 8),
          Expanded(child: History(values: [for (final h in history) h.cpu], color: C.accent, floor: 100)),
          // One bar for each logical processor.
          if (sys.cores.isNotEmpty) ...[const SizedBox(height: 8), Expanded(child: Cores(sys.cores))],
        ]),
      );

  Widget _gpu(Stats s, SystemStats sys, List<Stats> history) => Panel(
        caption: 'GPU',
        note: sys.gpuAsleep ? 'Asleep' : null,
        value: percent(s.gpu),
        aside: Temp(s.gpuTemp),
        child: Column(children: [
          Line('Clock', whole(sys.gpuClock, 'MHz')),
          Line('Memory clock', whole(sys.gpuMemClock, 'MHz')),
          Line('Memory', gigabytes(sys.gpuMemUsed, sys.gpuMemTotal)),
          Line(
            'Power',
            sys.gpuPower == null ? dash : '${sys.gpuPower!.round()}${sys.gpuPowerLimit == null ? '' : ' / ${sys.gpuPowerLimit!.round()}'} W',
          ),
          Expanded(child: History(values: [for (final h in history) h.gpu], color: C.violet, floor: 100)),
        ]),
      );

  Widget _memory(Stats s, SystemStats sys) {
    double? part(int? used, int? total) => used == null || total == null || total == 0 ? null : used / total;
    final ram = part(s.ramUsed, s.ramTotal);
    return Panel(
      caption: 'MEMORY',
      value: percent(ram == null ? null : ram * 100),
      child: Shrink(children: [
        Line('RAM', gigabytes(s.ramUsed, s.ramTotal)),
        Bar(ram),
        Line('Commit', gigabytes(sys.commitUsed, sys.commitLimit)),
        Bar(part(sys.commitUsed, sys.commitLimit)),
        Line('Page file', percent(sys.pageFile)),
        Bar(sys.pageFile == null ? null : sys.pageFile! / 100),
      ]),
    );
  }

  Widget _fps(Stats s, SystemStats sys, List<Stats> history, String? game) {
    String ms(double? v) => v == null ? dash : '${v.toStringAsFixed(1)} ms';
    final fps = s.fps;
    return Panel(
      caption: 'FPS',
      note: game,
      value: fps == null ? dash : '${fps.round()}',
      child: Column(children: [
        Line('Frame time', ms(fps == null || fps <= 0 ? null : 1000 / fps)),
        Line('Slowest frame', ms(sys.frameMsMax)),
        const SizedBox(height: 8),
        Expanded(child: History(values: [for (final h in history) h.fps], color: C.accent, floor: 60)),
      ]),
    );
  }

  Widget _disks(SystemStats sys) => Panel(
        caption: 'DISKS · MB/s',
        child: Shrink(children: [
          if (sys.disks.isEmpty) const Line('Space', dash),
          for (final d in sys.disks) ...[
            Line('${d.name}  ${(d.used / 1e9).round()} / ${(d.total / 1e9).round()} GB', 'R ${megabytes(d.read)}  W ${megabytes(d.write)}'),
            Bar(d.total == 0 ? null : d.used / d.total),
          ],
        ]),
      );

  Widget _network(Stats s, SystemStats sys) {
    String rates(double down, double up) => '↓ ${megabits(down)}  ↑ ${megabits(up)}';
    final busiest = [...sys.nets]..sort((a, b) => (b.down + b.up).compareTo(a.down + a.up));
    return Panel(
      caption: 'NETWORK · Mb/s',
      child: Shrink(children: [
        Line('All', rates(s.down, s.up)),
        const SizedBox(height: 8),
        if (busiest.isEmpty) const Line('Adapters', dash),
        for (final n in busiest) Line(n.name, rates(n.down, n.up)),
      ]),
    );
  }

  /// The temperatures that have no panel of their own, and the fans.
  Widget _sensors(SystemStats sys) => Panel(
        caption: 'TEMPS · FANS',
        child: Shrink(children: [
          if (sys.temps.isEmpty) const Line('Drives', dash),
          for (final t in sys.temps) Line(t.name, '${t.c.round()}°', color: tempColor(t.c)),
          const SizedBox(height: 8),
          if (sys.fans.isEmpty) const Line('Fans', dash),
          for (final f in sys.fans) Line('${f.name} fan', '${f.rpm} rpm'),
        ]),
      );

  Widget _battery(BatteryItem? b) {
    final watts = b?.watts, minutes = b?.minutes;
    return Panel(
      caption: 'BATTERY',
      value: percent(b?.percent),
      child: Shrink(children: [
        Bar(b == null ? null : b.percent / 100, color: b != null && !b.plugged && b.percent <= 20 ? C.watch : C.accent),
        const SizedBox(height: 8),
        Line('State', b == null ? dash : (b.charging ? 'Charging' : (b.plugged ? 'Plugged in' : 'On battery'))),
        Line('Rate', watts == null ? dash : '${watts > 0 ? '+' : ''}${watts.toStringAsFixed(1)} W'),
        Line(
          (b?.charging ?? false) ? 'Time to full' : 'Time left',
          minutes == null ? dash : (minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min'),
        ),
      ]),
    );
  }
}
