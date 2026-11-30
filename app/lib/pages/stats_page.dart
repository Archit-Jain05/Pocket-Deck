import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';

const _dash = '—';

Color tempColor(double? t) => t == null ? C.muted : (t >= 90 ? C.error : (t >= 80 ? C.watch : C.muted));

/// FPS, CPU and GPU in big dot figures with temperatures, a minute of
/// history, network and RAM. Fits one screen: no scrolling.
class StatsPage extends StatelessWidget {
  const StatsPage({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([session.stats, session.game]),
        builder: (context, _) {
          final s = session.stats.value;
          if (s == null) return const EmptyNote('Waiting for the laptop…');
          final game = session.game.value;
          final name = game?.state == 'started' ? game!.name : null;
          final history = session.statsHistory;

          final figures = [
            _Figure(caption: 'FPS', value: s.fps == null ? _dash : '${s.fps!.round()}'),
            _Figure(caption: 'CPU', value: '${s.cpu.round()}%', temp: s.cpuTemp, showTemp: true),
            _Figure(caption: 'GPU', value: s.gpu == null ? _dash : '${s.gpu!.round()}%', temp: s.gpuTemp, showTemp: true),
          ];
          final fpsChart = _Chart(caption: 'FPS · 60 s', series: [([for (final h in history) h.fps], C.accent)], floor: 60);
          final loadChart = _Chart(caption: 'CPU · GPU · 60 s', series: [
            ([for (final h in history) h.cpu], C.accent),
            ([for (final h in history) h.gpu], C.violet),
          ], floor: 100);
          final footer = _Footer(stats: s);

          return Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: LayoutBuilder(builder: (context, box) {
              final landscape = box.maxWidth > box.maxHeight;
              final header = name == null
                  ? null
                  : Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(children: [
                        const Icon(LucideIcons.gamepad2, size: 20, color: C.accent),
                        const SizedBox(width: 8),
                        Expanded(child: Text(name, style: Theme.of(context).textTheme.titleMedium, overflow: TextOverflow.ellipsis)),
                      ]),
                    );
              if (landscape && isTablet(context)) {
                return Row(spacing: 16, children: [
                  Expanded(child: Column(children: [?header, Expanded(child: Column(spacing: 8, children: [for (final f in figures) Expanded(child: f)]))])),
                  Expanded(child: Column(spacing: 8, children: [Expanded(child: fpsChart), Expanded(child: loadChart), footer])),
                ]);
              }
              if (landscape) {
                return Column(children: [
                  ?header,
                  Expanded(flex: 3, child: Row(spacing: 8, children: [for (final f in figures) Expanded(child: f)])),
                  const SizedBox(height: 8),
                  Expanded(flex: 2, child: Row(spacing: 8, children: [Expanded(child: fpsChart), Expanded(child: loadChart)])),
                  const SizedBox(height: 8),
                  footer,
                ]);
              }
              return Column(children: [
                ?header,
                Expanded(flex: 3, child: Column(spacing: 8, children: [for (final f in figures) Expanded(child: f)])),
                const SizedBox(height: 8),
                Expanded(flex: 2, child: Column(spacing: 8, children: [Expanded(child: fpsChart), Expanded(child: loadChart)])),
                const SizedBox(height: 8),
                footer,
              ]);
            }),
          );
        },
      );
}

class _Figure extends StatelessWidget {
  const _Figure({required this.caption, required this.value, this.temp, this.showTemp = false});
  final String caption, value;
  final double? temp;
  final bool showTemp;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Glass(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(caption, style: tag(t)),
              Expanded(
                child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: t.displayLarge!.copyWith(fontWeight: FontWeight.w600, fontFeatures: tnum))),
              ),
            ]),
          ),
          if (showTemp)
            Align(
              alignment: Alignment.bottomRight,
              child: Text(temp == null ? _dash : '${temp!.round()}°', style: mono(t.titleLarge!).copyWith(color: tempColor(temp))),
            ),
        ]),
      ),
    );
  }
}

class _Chart extends StatelessWidget {
  const _Chart({required this.caption, required this.series, required this.floor});
  final String caption;
  final List<(List<double?>, Color)> series;
  final double floor; // the top of the scale is at least this

  @override
  Widget build(BuildContext context) => Glass(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(caption, style: tag(Theme.of(context).textTheme)),
            const SizedBox(height: 8),
            Expanded(child: SizedBox.expand(child: CustomPaint(painter: _Lines(series, floor)))),
          ]),
        ),
      );
}

/// A minute of history, newest at the right: glowing lines like Montrack's run chart.
class _Lines extends CustomPainter {
  _Lines(this.series, this.floor);
  final List<(List<double?>, Color)> series;
  final double floor;

  @override
  void paint(Canvas canvas, Size size) {
    var top = floor;
    for (final (values, _) in series) {
      for (final v in values) {
        if (v != null && v > top) top = v;
      }
    }
    for (final (i, (values, color)) in series.indexed) {
      final path = Path();
      var drawing = false;
      for (final (j, v) in values.indexed) {
        if (v == null) {
          drawing = false;
          continue;
        }
        final p = Offset(size.width * (60 - values.length + j) / 59, size.height * (1 - v / top));
        drawing ? path.lineTo(p.dx, p.dy) : path.moveTo(p.dx, p.dy);
        drawing = true;
      }
      if (i == 0) {
        final fill = Path.from(path)
          ..lineTo(size.width, size.height)
          ..lineTo(size.width * (60 - values.length) / 59, size.height)
          ..close();
        canvas.drawPath(
            fill,
            Paint()
              ..shader = LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0)])
                  .createShader(Offset.zero & size));
      }
      canvas.drawPath(
          path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..strokeJoin = StrokeJoin.round);
    }
  }

  @override
  bool shouldRepaint(_Lines old) => true;
}

class _Footer extends StatelessWidget {
  const _Footer({required this.stats});
  final Stats stats;

  @override
  Widget build(BuildContext context) {
    final style = mono(Theme.of(context).textTheme.bodyLarge!);
    String mbps(double bytesPerSecond) => '${(bytesPerSecond * 8 / 1e6).toStringAsFixed(1)} Mb/s';
    Widget item(IconData icon, String text) => Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
          Icon(icon, size: 16, color: C.muted),
          Text(text, style: style),
        ]);
    return Wrap(spacing: 24, runSpacing: 8, children: [
      item(LucideIcons.arrowDown, mbps(stats.down)),
      item(LucideIcons.arrowUp, mbps(stats.up)),
      item(LucideIcons.memoryStick, '${(stats.ramUsed / 1e9).toStringAsFixed(1)} / ${(stats.ramTotal / 1e9).toStringAsFixed(1)} GB'),
    ]);
  }
}
