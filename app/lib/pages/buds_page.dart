import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'batteries_page.dart';
import 'tile.dart';

/// The Galaxy Buds connected to the laptop: their battery as one number (the
/// case's too, when it reports), noise control and the equaliser. The laptop
/// sends their state only while this page is in view.
class BudsPage extends StatefulWidget {
  const BudsPage({super.key, required this.session});
  final Session session;

  @override
  State<BudsPage> createState() => _BudsPageState();
}

class _BudsPageState extends State<BudsPage> {
  Session get session => widget.session;
  late final AppLifecycleListener _lifecycle;
  var _hidden = false;
  int?
  _noise; // the mode last asked for: the buds don't tell us which they are in
  int? _eq; // the preset last picked, until the buds say otherwise
  var _touch = true; // the buds don't say; they come with the touch controls on

  @override
  void initState() {
    super.initState();
    session.state.addListener(_onLink);
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _hidden = true;
        session.send(const BudsSub(false));
      },
      onShow: () {
        _hidden = false;
        session.send(const BudsSub(true));
      },
    );
    session.send(const BudsSub(true));
  }

  /// After a reconnect the laptop has forgotten the subscription: say it again.
  void _onLink() {
    if (session.state.value == LinkState.connected && !_hidden)
      session.send(const BudsSub(true));
  }

  @override
  void dispose() {
    session.state.removeListener(_onLink);
    _lifecycle.dispose();
    session.send(const BudsSub(false));
    super.dispose();
  }

  static const _presets = [
    'Normal',
    'Bass boost',
    'Soft',
    'Dynamic',
    'Clear',
    'Treble boost',
  ];
  static const _modes = [
    (1, 'Noise cancelling', LucideIcons.audioWaveform),
    (2, 'Ambient sound', LucideIcons.ear),
    (0, 'Off', LucideIcons.volumeX),
  ];

  /// Both buds as one number: the average of the ones that report.
  static int? _together(BudsState b) {
    final levels = [?b.left, ?b.right];
    return levels.isEmpty
        ? null
        : (levels.reduce((a, c) => a + c) / levels.length).round();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.buds,
    builder: (context, buds, _) {
      if (buds == null) return const EmptyNote('Waiting for the laptop…');
      if (!buds.connected)
        return const EmptyNote('No Galaxy Buds are connected to the laptop');
      if (buds.busy)
        return const EmptyNote(
          "Another program, probably Samsung's Galaxy Buds app, is using the buds. Close it on the laptop.",
        );
      final t = Theme.of(context).textTheme;
      final preset = _eq ?? buds.equaliser ?? 0;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          spacing: 8,
          children: [
            Expanded(
              child: Row(
                spacing: 8,
                children: [
                  // the three noise modes, one above the other
                  Expanded(
                    flex: 3,
                    child: Column(
                      spacing: 8,
                      children: [
                        for (final (mode, name, icon) in _modes)
                          Expanded(
                            child: _WideTile(
                              icon: icon,
                              label: name,
                              active: _noise == mode,
                              onTap: () {
                                setState(() => _noise = mode);
                                session.send(BudsCmd('noise', mode));
                              },
                            ),
                          ),
                      ],
                    ),
                  ),
                  // the equaliser: a preset list over what it does to the sound
                  Expanded(
                    flex: 5,
                    child: Glass(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          spacing: 8,
                          children: [
                            Row(
                              spacing: 8,
                              children: [
                                const Icon(
                                  LucideIcons.slidersHorizontal,
                                  size: 24,
                                  color: C.text,
                                ),
                                Flexible(
                                  child: Text(
                                    'Equaliser',
                                    style: t.bodyMedium!.copyWith(
                                      color: C.muted,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Align(
                                    alignment: Alignment.centerRight,
                                    child: ConstrainedBox(
                                      constraints: const BoxConstraints(
                                        maxWidth: 160,
                                      ),
                                      child: DropdownButton<int>(
                                        value: preset,
                                        isExpanded: true,
                                        underline: const SizedBox.shrink(),
                                        dropdownColor: C.surface,
                                        items: [
                                          for (final (i, name)
                                              in _presets.indexed)
                                            DropdownMenuItem(
                                              value: i,
                                              child: Text(name),
                                            ),
                                        ],
                                        onChanged: (v) {
                                          if (v == null) return;
                                          setState(() => _eq = v);
                                          session.send(BudsCmd('equaliser', v));
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(end: preset.toDouble()),
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeOut,
                                  builder: (context, at, _) => CustomPaint(
                                    painter: _Curve(
                                      at,
                                      t.bodySmall!.copyWith(
                                        color: C.muted,
                                        fontFeatures: tnum,
                                      ),
                                    ),
                                    size: Size.infinite,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  // the battery, and the touch controls
                  Expanded(
                    flex: 3,
                    child: Column(
                      spacing: 8,
                      children: [
                        Expanded(
                          flex: 3,
                          child: Row(
                            spacing: 8,
                            children: [
                              Expanded(
                                child: BatteryTile(
                                  DeviceBattery(
                                    name: 'Buds',
                                    level: _together(buds),
                                    kind: 'earbuds',
                                    charging: false,
                                  ),
                                ),
                              ),
                              // the case only when it says how full it is
                              if (buds.caseLevel != null)
                                Expanded(
                                  child: BatteryTile(
                                    DeviceBattery(
                                      name: 'Case',
                                      level: buds.caseLevel,
                                      kind: 'bluetooth',
                                      charging: false,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Expanded(
                          flex: 2,
                          child: _WideTile(
                            icon: LucideIcons.hand,
                            label: 'Touch controls',
                            active: _touch,
                            switchLike: true,
                            onTap: () {
                              setState(() => _touch = !_touch);
                              session.send(BudsCmd('touch', _touch ? 1 : 0));
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// What each preset does to the sound, in decibels at seven bands from 63 Hz to
/// 16 kHz. A sketch of each preset's character, not a measurement of the buds.
const _freqs = <double>[63, 160, 400, 1000, 2500, 6300, 16000];
const _bands = [
  [0.0, 0, 0, 0, 0, 0, 0], // normal
  [6.0, 5, 3, 1, 0, 0, 0], // bass boost
  [1.0, 1, 0, -1, -2, -3, -3], // soft
  [4.0, 2, 0, -1, 0, 2, 4], // dynamic
  [-1.0, 0, 0, 1, 2, 3, 3], // clear
  [0.0, 0, 0, 1, 3, 5, 6], // treble boost
];

/// An equaliser response graph: frequency on a log scale along the bottom,
/// gain in dB up the left, a grid behind, and the curve through the bands with
/// a soft fill to the 0 dB line and a dot at each band.
class _Curve extends CustomPainter {
  const _Curve(this.preset, this.label);
  final double preset; // fractional while it moves from one preset to the next
  final TextStyle label;

  static const _range = 12.0; // dB either way
  static const _low = 20.0, _high = 20000.0;

  List<double> get _gains {
    final from = preset.floor().clamp(0, _bands.length - 1),
        to = preset.ceil().clamp(0, _bands.length - 1),
        f = preset - preset.floor();
    return [
      for (var i = 0; i < _freqs.length; i++)
        _bands[from][i] + (_bands[to][i] - _bands[from][i]) * f,
    ];
  }

  TextPainter _text(String s) => TextPainter(
    text: TextSpan(text: s, style: label),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  void paint(Canvas canvas, Size size) {
    // room for the dB labels on the left and the Hz labels underneath
    final dbWidth = _text('+12').width + 8, hzHeight = _text('1k').height + 8;
    final plot = Rect.fromLTRB(dbWidth, 4, size.width, size.height - hzHeight);
    double x(double hz) =>
        plot.left + plot.width * (math.log(hz / _low) / math.log(_high / _low));
    double y(double db) => plot.center.dy - db / _range * plot.height / 2;

    final grid = Paint()
      ..color = C.line.withValues(alpha: 0.5)
      ..strokeWidth = 1;
    // gain lines and their labels
    for (final db in const <double>[-12, -6, 0, 6, 12]) {
      canvas.drawLine(
        Offset(plot.left, y(db)),
        Offset(plot.right, y(db)),
        db == 0
            ? (Paint()
                ..color = C.muted.withValues(alpha: 0.6)
                ..strokeWidth = 1)
            : grid,
      );
      final tp = _text(db > 0 ? '+${db.round()}' : '${db.round()}');
      tp.paint(canvas, Offset(dbWidth - 8 - tp.width, y(db) - tp.height / 2));
    }
    // frequency lines (log) and their labels
    for (final (hz, name) in [
      (50.0, '50'),
      (100.0, '100'),
      (500.0, '500'),
      (1000.0, '1k'),
      (5000.0, '5k'),
      (10000.0, '10k'),
    ]) {
      canvas.drawLine(
        Offset(x(hz), plot.top),
        Offset(x(hz), plot.bottom),
        grid,
      );
      final tp = _text(name);
      tp.paint(
        canvas,
        Offset(
          (x(hz) - tp.width / 2).clamp(plot.left, plot.right - tp.width),
          plot.bottom + 8,
        ),
      );
    }

    // the curve: flat to the edges, smooth through the bands
    final g = _gains;
    final points = [
      Offset(plot.left, y(g.first)),
      for (var i = 0; i < g.length; i++) Offset(x(_freqs[i]), y(g[i])),
      Offset(plot.right, y(g.last)),
    ];
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final a = points[i], b = points[i + 1], h = (b.dx - a.dx) / 2;
      path.cubicTo(a.dx + h, a.dy, b.dx - h, b.dy, b.dx, b.dy);
    }
    final zero = y(0);
    final fill = Path.from(path)
      ..lineTo(plot.right, zero)
      ..lineTo(plot.left, zero)
      ..close();
    canvas.save();
    canvas.clipRect(plot);
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            C.accent.withValues(alpha: 0.32),
            C.accent.withValues(alpha: 0.04),
            C.accent.withValues(alpha: 0.32),
          ],
        ).createShader(plot),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = C.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.restore();
    for (var i = 0; i < g.length; i++) {
      final p = Offset(x(_freqs[i]), y(g[i]));
      canvas.drawCircle(p, 5, Paint()..color = C.accent);
      canvas.drawCircle(p, 2, Paint()..color = const Color(0xFF0B0C0F));
    }
  }

  @override
  bool shouldRepaint(_Curve old) => old.preset != preset || old.label != label;
}

/// A wide tile: its icon, then its name, then (for a switch) the switch, in the
/// glass tiles' look, with the blue edge while it's on.
class _WideTile extends StatelessWidget {
  const _WideTile({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.switchLike = false,
  });
  final IconData icon;
  final String label;
  final bool active, switchLike;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      selected: active,
      child: Glass(
        child: DecoratedBox(
          position: DecorationPosition.foreground,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: active && !switchLike
                ? Border.all(color: C.accent, width: 2)
                : null,
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () {
                onTap();
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  spacing: switchLike ? 8 : 16,
                  children: [
                    Icon(icon, size: 32, color: C.text),
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: switchLike
                            ? Theme.of(context).textTheme.bodyMedium
                            : Theme.of(context).textTheme.bodyLarge,
                      ),
                    ),
                    if (switchLike)
                      ExcludeSemantics(
                        child: IgnorePointer(
                          child: Transform.scale(
                            scale: 0.8,
                            child: Switch(value: active, onChanged: (_) {}),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
