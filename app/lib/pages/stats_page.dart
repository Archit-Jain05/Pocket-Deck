import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'stats_parts.dart';
import 'tile.dart';

/// The laptop at a glance, as one open panel with no cards: the processor and
/// the graphics card on the left, each with its figure, temperature and the
/// last minute drawn large; on the right a column of smaller readings (graphics card,
/// disks, network, battery, fans, frame rate) divided from them by one hairline.
/// What it can't read shows a dash.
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
          final main = [_cpu(s, sys, history), _memory(s, history)];
          final side = _Side(s, sys, game?.state == 'started' ? game!.name : null, history);
          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth > box.maxHeight;
              // Drawn for a phone; a bigger screen shows the same thing, larger.
              final base = wide ? const Size(832, 336) : const Size(376, 600);
              final scale = math.max(1.0, math.min(box.maxWidth / base.width, box.maxHeight / base.height));
              final bands = Column(spacing: 16, children: [for (final b in main) Expanded(child: b)]);
              return FittedBox(
                child: SizedBox.fromSize(
                  size: box.biggest / scale,
                  child: wide
                      ? Row(spacing: 24, children: [
                          Expanded(flex: 3, child: bands),
                          const VerticalDivider(width: 1, color: C.line),
                          Expanded(flex: 2, child: side),
                        ])
                      : Column(spacing: 16, children: [
                          Expanded(flex: 5, child: bands),
                          const Divider(height: 1, color: C.line),
                          Expanded(flex: 4, child: side),
                        ]),
                ),
              );
            }),
          );
        },
      );

  Widget _cpu(Stats s, SystemStats sys, List<Stats> history) => _Band(
        'CPU',
        s.cpu,
        temp: s.cpuTemp,
        detail: sys.cpuClock == null ? '' : '${(sys.cpuClock! / 1000).toStringAsFixed(1)} GHz',
        values: [for (final h in history) h.cpu],
        color: C.accent,
      );

  Widget _memory(Stats s, List<Stats> history) => _Band(
        'RAM',
        s.ramTotal == 0 ? null : s.ramUsed / s.ramTotal * 100,
        temp: null,
        detail: gigabytes(s.ramUsed, s.ramTotal),
        values: [for (final h in history) h.ramTotal == 0 ? null : h.ramUsed / h.ramTotal * 100],
        color: C.violet,
      );
}

/// A big reading with its last minute beside it.
class _Band extends StatelessWidget {
  const _Band(this.label, this.value, {required this.temp, required this.detail, required this.values, required this.color});
  final String label, detail;
  final double? value, temp; // value: a percentage
  final List<double?> values;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 16, children: [
      SizedBox(
        width: 150,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: tag(t)),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Smooth(value, builder: (context, v) => Text(percent(v), style: mono(t.displayMedium!).copyWith(fontSize: 52, height: 1.1))),
          ),
          if (temp != null) Temp(temp),
          if (detail.isNotEmpty) FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(detail, style: t.bodySmall!.copyWith(color: C.muted, fontFeatures: tnum))),
        ]),
      ),
      // hairlines at 0, half and full, so the graph's room shows before it fills
      Expanded(
        child: DecoratedBox(
          decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line), bottom: BorderSide(color: C.line))),
          child: Stack(fit: StackFit.expand, children: [
            const Align(child: Divider(height: 1, color: C.line)),
            History(values: values, color: color, floor: 100),
          ]),
        ),
      ),
    ]);
  }
}

/// The smaller readings, top to bottom; shrunk to fit when there are many disks
/// or fans, so nothing scrolls.
class _Side extends StatelessWidget {
  const _Side(this.s, this.sys, this.game, this.history);
  final List<Stats> history;
  final Stats s;
  final SystemStats sys;
  final String? game;

  @override
  Widget build(BuildContext context) {
    final b = sys.battery, minutes = b?.minutes, watts = b?.watts;
    final state = b == null ? dash : (b.charging ? 'Charging' : (b.plugged ? 'Plugged in' : 'On battery'));
    final left = minutes == null ? '' : ' · ${minutes < 60 ? '$minutes min' : '${minutes ~/ 60} h ${minutes % 60} min'}';
    final fps = s.fps;
    return LayoutBuilder(
      builder: (context, box) => Align(
        alignment: Alignment.centerLeft,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: SizedBox(
            width: box.maxWidth,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
              _Pair('GPU', sys.gpuAsleep ? 'Asleep' : [percent(s.gpu), if (s.gpuTemp != null) '${s.gpuTemp!.round()}°', if (sys.gpuPower != null) '${sys.gpuPower!.round()} W'].join(' · ')),
              _NetGraph(history),
              _Pair('Down', '${megabits(s.down)} Mb/s'),
              _Pair('Up', '${megabits(s.up)} Mb/s'),
              _Meter(
                'Battery',
                percent(b?.percent),
                b == null ? null : b.percent / 100,
                color: b != null && !b.plugged && b.percent <= 20 ? C.watch : C.accent,
                detail: '$state${watts == null ? '' : ' · ${watts > 0 ? '+' : ''}${watts.toStringAsFixed(1)} W'}$left',
              ),
              for (final f in sys.fans) _Pair('${f.name} fan', '${f.rpm} rpm'),
              _Pair(game ?? 'FPS', fps == null ? 'No game' : '${fps.round()}${fps <= 0 ? '' : ' · ${(1000 / fps).toStringAsFixed(1)} ms'}', accent: game != null),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A name on the left, its figure on the right.
class _Pair extends StatelessWidget {
  const _Pair(this.label, this.value, {this.accent = false});
  final String label, value;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme.bodyMedium!;
    // A long figure shrinks to fit a narrow card; the name keeps at least a third.
    return LayoutBuilder(
      builder: (context, box) => Row(spacing: 16, children: [
        Expanded(child: Text(label, style: t.copyWith(color: accent ? C.accent : C.muted), maxLines: 1, overflow: TextOverflow.ellipsis)),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: box.maxWidth * 2 / 3),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(value, style: mono(t, weight: 500), maxLines: 1)),
        ),
      ]),
    );
  }
}

/// A reading with how full it is beneath, and a line more if there is one.
class _Meter extends StatelessWidget {
  const _Meter(this.label, this.value, this.part, {this.color, this.detail});
  final String label, value;
  final double? part;
  final Color? color;
  final String? detail;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 8, children: [
        _Pair(label, value),
        Bar(part, color: color),
        if (detail != null) Text(detail!, style: Theme.of(context).textTheme.bodySmall!.copyWith(color: C.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
      ]);
}

/// The last minute of the network: download in blue over upload in violet, on one scale.
class _NetGraph extends StatelessWidget {
  const _NetGraph(this.history);
  final List<Stats> history;

  @override
  Widget build(BuildContext context) {
    final down = [for (final h in history) h.down * 8 / 1e6], up = [for (final h in history) h.up * 8 / 1e6];
    // both lines share the taller one's scale
    final floor = [1.0, ...down, ...up].reduce((a, b) => a > b ? a : b);
    return SizedBox(
      height: 56,
      child: DecoratedBox(
        decoration: const BoxDecoration(border: Border(top: BorderSide(color: C.line), bottom: BorderSide(color: C.line))),
        child: Stack(fit: StackFit.expand, children: [
          History(values: up, color: C.violet, floor: floor),
          History(values: down, color: C.accent, floor: floor),
        ]),
      ),
    );
  }
}
