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
  int? _noise; // the mode last asked for: the buds don't tell us which they are in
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
    if (session.state.value == LinkState.connected && !_hidden) session.send(const BudsSub(true));
  }

  @override
  void dispose() {
    session.state.removeListener(_onLink);
    _lifecycle.dispose();
    session.send(const BudsSub(false));
    super.dispose();
  }

  static const _presets = ['Normal', 'Bass boost', 'Soft', 'Dynamic', 'Clear', 'Treble boost'];
  static const _modes = [(1, 'Noise cancelling', LucideIcons.audioWaveform), (2, 'Ambient sound', LucideIcons.ear), (0, 'Off', LucideIcons.volumeX)];

  /// Both buds as one number: the average of the ones that report.
  static int? _together(BudsState b) {
    final levels = [?b.left, ?b.right];
    return levels.isEmpty ? null : (levels.reduce((a, c) => a + c) / levels.length).round();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.buds,
    builder: (context, buds, _) {
      if (buds == null) return const EmptyNote('Waiting for the laptop…');
      if (!buds.connected) return const EmptyNote('No Galaxy Buds are connected to the laptop');
      if (buds.busy) return const EmptyNote("Another program, probably Samsung's Galaxy Buds app, is using the buds. Close it on the laptop.");
      final t = Theme.of(context).textTheme;
      final preset = _eq ?? buds.equaliser ?? 0;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          spacing: 8,
          children: [
            Text(buds.name ?? 'Galaxy Buds', style: t.titleMedium!.copyWith(color: C.muted)),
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
                                const Icon(LucideIcons.slidersHorizontal, size: 24, color: C.text),
                                Text('Equaliser', style: t.bodyMedium!.copyWith(color: C.muted)),
                                const Spacer(),
                                SizedBox(
                                  width: 160,
                                  child: DropdownButton<int>(
                                    value: preset,
                                    isExpanded: true,
                                    underline: const SizedBox.shrink(),
                                    dropdownColor: C.surface,
                                    items: [for (final (i, name) in _presets.indexed) DropdownMenuItem(value: i, child: Text(name))],
                                    onChanged: (v) {
                                      if (v == null) return;
                                      setState(() => _eq = v);
                                      session.send(BudsCmd('equaliser', v));
                                    },
                                  ),
                                ),
                              ],
                            ),
                            Expanded(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(end: preset.toDouble()),
                                  duration: const Duration(milliseconds: 300),
                                  curve: Curves.easeOut,
                                  builder: (context, at, _) => CustomPaint(painter: _Curve(at), size: Size.infinite),
                                ),
                              ),
                            ),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                for (final label in ['Bass', 'Mid', 'Treble']) Text(label, style: t.bodySmall!.copyWith(color: C.muted)),
                              ],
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
                                child: BatteryTile(DeviceBattery(name: 'Buds', level: _together(buds), kind: 'earbuds', charging: false)),
                              ),
                              // the case only when it says how full it is
                              if (buds.caseLevel != null)
                                Expanded(
                                  child: BatteryTile(DeviceBattery(name: 'Case', level: buds.caseLevel, kind: 'bluetooth', charging: false)),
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

/// What each preset does to the sound, from bass (left) to treble (right), in
/// decibels over seven bands. Shown as a curve; a sketch of the preset's character,
/// not a measurement.
const _bands = [
  [0.0, 0, 0, 0, 0, 0, 0], // normal
  [6.0, 5, 3, 1, 0, 0, 0], // bass boost
  [1.0, 1, 0, -1, -2, -3, -3], // soft
  [4.0, 2, 0, -1, 0, 2, 4], // dynamic
  [-1.0, 0, 0, 1, 2, 3, 3], // clear
  [0.0, 0, 0, 1, 3, 5, 6], // treble boost
];

class _Curve extends CustomPainter {
  const _Curve(this.preset);
  final double preset; // fractional while it moves from one to the next

  List<double> get _gains {
    final from = preset.floor().clamp(0, _bands.length - 1), to = preset.ceil().clamp(0, _bands.length - 1), f = preset - preset.floor();
    return [for (var i = 0; i < 7; i++) _bands[from][i] + (_bands[to][i] - _bands[from][i]) * f];
  }

  @override
  void paint(Canvas canvas, Size size) {
    const range = 8.0; // decibels either way
    final g = _gains;
    Offset at(int i) => Offset(size.width * i / (g.length - 1), size.height / 2 - g[i] / range * size.height / 2);
    final mid = size.height / 2;
    // faint lines every 4 dB, the middle (no change) a little stronger
    for (final db in [-4.0, 0.0, 4.0]) {
      final y = mid - db / range * mid;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), Paint()..color = C.line.withValues(alpha: db == 0 ? 1 : 0.5));
    }
    final path = Path()..moveTo(at(0).dx, at(0).dy);
    for (var i = 0; i < g.length - 1; i++) {
      final a = at(i), b = at(i + 1), h = (b.dx - a.dx) / 2;
      path.cubicTo(a.dx + h, a.dy, b.dx - h, b.dy, b.dx, b.dy);
    }
    final fill = Path.from(path)
      ..lineTo(size.width, mid)
      ..lineTo(0, mid)
      ..close();
    canvas.drawPath(fill, Paint()..color = C.accent.withValues(alpha: 0.18));
    canvas.drawPath(
      path,
      Paint()
        ..color = C.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_Curve old) => old.preset != preset;
}

/// A wide tile: its icon, then its name, then (for a switch) the switch, in the
/// glass tiles' look, with the blue edge while it's on.
class _WideTile extends StatelessWidget {
  const _WideTile({required this.icon, required this.label, required this.active, required this.onTap, this.switchLike = false});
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
            border: active && !switchLike ? Border.all(color: C.accent, width: 2) : null,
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
                  spacing: 16,
                  children: [
                    Icon(icon, size: 32, color: C.text),
                    Expanded(
                      child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.bodyLarge),
                    ),
                    if (switchLike)
                      ExcludeSemantics(
                        child: IgnorePointer(
                          child: Switch(value: active, onChanged: (_) {}),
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
