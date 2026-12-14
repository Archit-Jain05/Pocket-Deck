import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';

const _powerModes = ['Best efficiency', 'Balanced', 'Best performance'];

/// System pages now on screen, per session: swiping from one to another must
/// not end the subscription.
final _shown = Expando<int>();

/// Keeps the laptop sending its quick settings while [child] is on screen
/// (the clock's tiles), sharing the count with the system pages.
class SystemWatch extends StatefulWidget {
  const SystemWatch({super.key, required this.session, required this.child});
  final Session session;
  final Widget child;

  @override
  State<SystemWatch> createState() => _SystemWatchState();
}

class _SystemWatchState extends State<SystemWatch> {
  late final Session session = widget.session; // the one counted, even if the widget is handed another

  void _onLink() {
    if (session.state.value == LinkState.connected) session.send(const SystemSub(true));
  }

  @override
  void initState() {
    super.initState();
    _shown[session] = (_shown[session] ?? 0) + 1;
    session.state.addListener(_onLink);
    session.send(const SystemSub(true));
  }

  @override
  void dispose() {
    session.state.removeListener(_onLink);
    final left = _shown[session]! - 1;
    _shown[session] = left;
    if (left == 0) session.send(const SystemSub(false));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The laptop's quick settings: five switches over brightness, volume and
/// mute. The laptop sends their state only while this page is in view.
class SystemPage extends StatefulWidget {
  const SystemPage({super.key, required this.session});
  final Session session;

  @override
  State<SystemPage> createState() => _SystemPageState();
}

class _SystemPageState extends State<SystemPage> {
  Session get session => widget.session;
  late final AppLifecycleListener _lifecycle;
  var _hidden = false;

  @override
  void initState() {
    super.initState();
    _shown[session] = (_shown[session] ?? 0) + 1;
    session.state.addListener(_onLink);
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _hidden = true;
        session.send(const SystemSub(false));
      },
      onShow: () {
        _hidden = false;
        session.send(const SystemSub(true));
      },
    );
    session.send(const SystemSub(true));
  }

  /// After a reconnect the laptop has forgotten the subscription: say it again.
  void _onLink() {
    if (session.state.value == LinkState.connected && !_hidden) session.send(const SystemSub(true));
  }

  @override
  void dispose() {
    session.state.removeListener(_onLink);
    _lifecycle.dispose();
    final left = _shown[session]! - 1;
    _shown[session] = left;
    if (left == 0) session.send(const SystemSub(false));
    super.dispose();
  }

  void _set(String op, int value) => session.send(SystemCmd(op, value));

  /// Turning a radio off can cut the phone's own link, so ask first.
  Future<void> _radio(String op, String name, bool on, String link) async {
    if (!on) return _set(op, 1);
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) {
        Widget button(String label, bool answer) => TextButton(
              onPressed: () {
                Navigator.pop(context, answer);
              },
              child: Text(label),
            );
        return AlertDialog(
          title: Text('Turn off $name?'),
          content: Text('If this phone is connected $link, it will lose the laptop and can’t turn $name back on.'),
          actions: [button('Cancel', false), button('Turn off', true)],
        );
      },
    );
    if (sure == true && mounted) _set(op, 0);
  }

  Future<void> _powerMode(int now) async {
    final mode = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: C.surface,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, name) in _powerModes.indexed)
            ListTile(
              title: Text(name),
              trailing: i == now ? const Icon(LucideIcons.check, color: C.text) : null,
              onTap: () {
                Navigator.pop(context, i);
              },
            ),
        ]),
      ),
    );
    if (mode != null && mounted) _set('power_mode', mode);
  }

  /// A setting's tile: its name over its state. A null [state] is a control
  /// the laptop can't offer.
  Widget _tile(String name, String? state, IconData icon, {bool active = false, VoidCallback? onTap}) => DeckTile(
        icon: Icon(icon, size: 32, color: C.text), // white; an unavailable control is dimmed as a whole
        label: '$name\n${state ?? 'Unavailable'}',
        active: active,
        dim: state == null,
        onTap: state == null ? null : onTap,
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([session.controls, session.volume]),
        builder: (context, _) {
          final s = session.controls.value;
          if (s == null) return const EmptyNote('Waiting for the laptop…');
          final volume = session.volume.value;
          final wifi = s.wifi, bluetooth = s.bluetooth, mic = s.micMuted, power = s.powerMode, saver = s.batterySaver;
          String? onOff(bool? on) => on == null ? null : (on ? 'On' : 'Off');

          return DeckGrid(children: [
            _tile('Wi-Fi', wifi == true ? s.network ?? 'On' : onOff(wifi), wifi == false ? LucideIcons.wifiOff : LucideIcons.wifi,
                active: wifi == true, onTap: () => _radio('wifi', 'Wi-Fi', wifi!, 'by wireless debugging')),
            _tile('Bluetooth', onOff(bluetooth), bluetooth == false ? LucideIcons.bluetoothOff : LucideIcons.bluetooth,
                active: bluetooth == true, onTap: () => _radio('bluetooth', 'Bluetooth', bluetooth!, 'to the laptop over Bluetooth')),
            _tile('Mic', mic == null ? null : (mic ? 'Muted' : 'On'), mic == true ? LucideIcons.micOff : LucideIcons.mic,
                active: mic == true, onTap: () => _set('mic_mute', mic! ? 0 : 1)),
            _tile('Power', power == null ? null : _powerModes.elementAtOrNull(power), LucideIcons.zap, onTap: () => _powerMode(power!)),
            // Windows lets a program read battery saver, not switch it.
            _tile('Battery saver', onOff(saver), LucideIcons.batteryMedium, active: saver == true),
            Wide(
              child: _Level(
                label: 'Brightness',
                icon: LucideIcons.sun,
                value: s.brightness == null ? null : s.brightness! / 100,
                every: const Duration(milliseconds: 250), // each change costs the laptop a WMI call
                onSend: (v) => _set('brightness', (v * 100).round()),
              ),
            ),
            Wide(
              child: _Level(
                label: 'Volume',
                icon: LucideIcons.volume2,
                value: volume?.level,
                every: const Duration(milliseconds: 100),
                onSend: (v) => session.send(VolumeCmd(op: 'set', level: v)),
              ),
            ),
            _tile('Sound', volume == null ? null : (volume.muted ? 'Muted' : 'On'), volume?.muted == true ? LucideIcons.volumeX : LucideIcons.volume2,
                active: volume?.muted == true, onTap: () => session.send(const VolumeCmd(op: 'mute'))),
          ]);
        },
      );
}

/// A 0..1 slider on glass. Follows [value], and while dragging sends at most
/// once per [every], ending on the exact last value. A null value is a control
/// the laptop can't offer.
// ponytail: the same throttle as the buttons page's volume slider; merge the two once the screen branches are in.
class _Level extends StatefulWidget {
  const _Level({required this.label, required this.icon, required this.value, required this.every, required this.onSend});
  final String label;
  final IconData icon;
  final double? value;
  final Duration every;
  final ValueChanged<double> onSend;

  @override
  State<_Level> createState() => _LevelState();
}

class _LevelState extends State<_Level> {
  double? _dragged;
  double? _pending;
  Timer? _gate;

  @override
  void dispose() {
    _gate?.cancel();
    super.dispose();
  }

  void _changed(double v) {
    setState(() => _dragged = v);
    if (_gate == null) {
      widget.onSend(v);
      _gate = Timer(widget.every, _flush);
    } else {
      _pending = v;
    }
  }

  void _flush() {
    _gate = null;
    final p = _pending;
    if (p == null) return;
    _pending = null;
    widget.onSend(p);
    _gate = Timer(widget.every, _flush);
  }

  void _ended(double v) {
    setState(() => _dragged = null);
    _pending = v;
    if (_gate == null) _flush();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme.bodyMedium!;
    final available = widget.value != null;
    final shown = (_dragged ?? widget.value ?? 0).clamp(0.0, 1.0);
    return Opacity(
      opacity: available ? 1 : 0.48,
      child: Glass(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(widget.icon, color: C.text), // white; the whole card dims when unavailable
              const SizedBox(width: 8),
              Expanded(child: Text(widget.label, style: t, overflow: TextOverflow.ellipsis)),
              Flexible(child: FittedBox(fit: BoxFit.scaleDown, child: Text(available ? '${(shown * 100).round()}%' : 'Unavailable', style: mono(t)))),
            ]),
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: Slider(
                  value: shown,
                  onChangeStart: (_) => buzz(),
                  onChanged: available ? _changed : null,
                  onChangeEnd: _ended,
                ),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
