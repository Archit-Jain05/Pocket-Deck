import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'batteries_page.dart';
import 'tile.dart';

/// The Galaxy Buds connected to the laptop: each bud's battery and where it
/// is, and the case's. Read-only. The laptop sends their state only while this
/// page is in view.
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

  static const _modes = [(1, 'Noise cancelling', LucideIcons.audioWaveform), (2, 'Ambient sound', LucideIcons.ear), (0, 'Off', LucideIcons.volumeX)];

  static String _where(String? place) => switch (place) {
    'ear' => 'in ear',
    'out' => 'out',
    'case' => 'in case',
    _ => '',
  };

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.buds,
    builder: (context, buds, _) {
      if (buds == null) return const EmptyNote('Waiting for the laptop…');
      if (!buds.connected) return const EmptyNote('No Galaxy Buds are connected to the laptop');
      if (buds.busy) return const EmptyNote("Another program, probably Samsung's Galaxy Buds app, is using the buds. Close it on the laptop.");
      String label(String side, String? place) => _where(place).isEmpty ? side : '$side · ${_where(place)}';
      final t = Theme.of(context).textTheme;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          spacing: 8,
          children: [
            Text(buds.name ?? 'Galaxy Buds', style: t.titleMedium!.copyWith(color: C.muted)),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  Expanded(
                    child: BatteryTile(DeviceBattery(name: label('Left', buds.leftPlace), level: buds.left, kind: 'earbuds', charging: false)),
                  ),
                  Expanded(
                    child: BatteryTile(DeviceBattery(name: label('Right', buds.rightPlace), level: buds.right, kind: 'earbuds', charging: false)),
                  ),
                  Expanded(
                    child: BatteryTile(DeviceBattery(name: 'Case', level: buds.caseLevel, kind: 'bluetooth', charging: false)),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 88,
              child: Row(
                spacing: 8,
                children: [
                  for (final (mode, name, icon) in _modes)
                    Expanded(
                      child: DeckTile(
                        icon: Icon(icon, size: 32, color: C.text),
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
          ],
        ),
      );
    },
  );
}
