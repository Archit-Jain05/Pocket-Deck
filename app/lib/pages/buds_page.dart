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

  Future<void> _pickPreset(int now) async {
    final preset = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: C.surface,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final (i, name) in _presets.indexed)
                ListTile(
                  title: Text(name),
                  trailing: i == now ? const Icon(LucideIcons.check, color: C.text) : null,
                  onTap: () {
                    Navigator.pop(context, i);
                  },
                ),
            ],
          ),
        ),
      ),
    );
    if (preset == null || !mounted) return;
    setState(() => _eq = preset);
    session.send(BudsCmd('equaliser', preset));
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: session.buds,
    builder: (context, buds, _) {
      if (buds == null) return const EmptyNote('Waiting for the laptop…');
      if (!buds.connected) return const EmptyNote('No Galaxy Buds are connected to the laptop');
      if (buds.busy) return const EmptyNote("Another program, probably Samsung's Galaxy Buds app, is using the buds. Close it on the laptop.");
      final t = Theme.of(context).textTheme;
      final preset = _presets[_eq ?? buds.equaliser ?? 0];
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          spacing: 8,
          children: [
            Text(buds.name ?? 'Galaxy Buds', style: t.titleMedium!.copyWith(color: C.muted)),
            // the batteries, small, so the controls below have the room
            SizedBox(
              height: 128,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 8,
                children: [
                  SizedBox(
                    width: 144,
                    child: BatteryTile(DeviceBattery(name: 'Buds', level: _together(buds), kind: 'earbuds', charging: false)),
                  ),
                  // the case only when it says how full it is
                  if (buds.caseLevel != null)
                    SizedBox(
                      width: 144,
                      child: BatteryTile(DeviceBattery(name: 'Case', level: buds.caseLevel, kind: 'bluetooth', charging: false)),
                    ),
                ],
              ),
            ),
            Expanded(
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
                  Expanded(
                    child: DeckTile(
                      icon: const Icon(LucideIcons.slidersHorizontal, size: 32, color: C.text),
                      label: 'Equaliser\n$preset',
                      onTap: () => _pickPreset(_eq ?? buds.equaliser ?? 0),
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
