import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../layout.dart';
import '../look/look.dart';

/// The shortcut builder's pieces: exactly the laptop's grammar (Deck.Core KeyCombo).
const shortcutModifiers = ['ctrl', 'shift', 'alt', 'win'];
final shortcutKeys = <String>[
  for (var c = 'a'.codeUnitAt(0); c <= 'z'.codeUnitAt(0); c++) String.fromCharCode(c),
  for (var d = 0; d <= 9; d++) '$d',
  for (var f = 1; f <= 24; f++) 'f$f',
  'enter', 'esc', 'tab', 'space', 'backspace', 'delete', 'insert', 'home', 'end', 'pgup', 'pgdn',
  'up', 'down', 'left', 'right', 'printscreen',
];

/// Modifiers in a fixed order, each once, then the key.
String buildCombo(Iterable<String> modifiers, String key) {
  final on = modifiers.toSet();
  return [for (final m in shortcutModifiers) if (on.contains(m)) m, key].join('+');
}

String keyLabel(String k) => k.length == 1 ? k.toUpperCase() : '${k[0].toUpperCase()}${k.substring(1)}';
String comboLabel(String combo) => combo.split('+').map(keyLabel).join(' + ');

const mediaOps = {'playpause': 'Play / pause', 'next': 'Next', 'prev': 'Previous', 'stop': 'Stop'};
const volumeOps = {'slider': 'Volume slider', 'up': 'Volume up', 'down': 'Volume down', 'mute': 'Mute'};

IconData mediaIcon(String op) => switch (op) {
      'playpause' => LucideIcons.play,
      'next' => LucideIcons.skipForward,
      'prev' => LucideIcons.skipBack,
      _ => LucideIcons.square,
    };

IconData volumeIcon(String op) => switch (op) {
      'up' => LucideIcons.volume2,
      'down' => LucideIcons.volume1,
      'mute' => LucideIcons.volumeX,
      _ => LucideIcons.slidersHorizontal,
    };

/// Choose a media, volume or shortcut button. Null if cancelled. As a
/// workflow [step]: media and shortcuts only.
Future<Tile?> addTile(BuildContext context, {bool step = false}) =>
    Navigator.of(context).push<Tile>(MaterialPageRoute(fullscreenDialog: true, builder: (_) => _AddTile(step: step)));

class _AddTile extends StatefulWidget {
  const _AddTile({required this.step});
  final bool step;

  @override
  State<_AddTile> createState() => _AddTileState();
}

class _AddTileState extends State<_AddTile> {
  final mods = <String>{};
  String? key;
  final label = TextEditingController();

  @override
  void dispose() {
    label.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget heading(String s) => Padding(padding: const EdgeInsets.fromLTRB(16, 24, 16, 8), child: Text(s.toUpperCase(), style: tag(t)));
    final combo = key == null ? null : buildCombo(mods, key!);
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(backgroundColor: C.bg, title: Text(widget.step ? 'Add a step' : 'Add a button')),
      body: ListView(padding: const EdgeInsets.only(bottom: 48), children: [
        heading('Media'),
        for (final e in mediaOps.entries)
          ListTile(leading: Icon(mediaIcon(e.key)), title: Text(e.value), onTap: () => Navigator.pop(context, MediaTile(e.key))),
        if (!widget.step) ...[
          heading('Volume'),
          for (final e in volumeOps.entries)
            ListTile(leading: Icon(volumeIcon(e.key)), title: Text(e.value), onTap: () => Navigator.pop(context, VolumeTile(e.key))),
        ],
        heading('Shortcut'),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final m in shortcutModifiers)
                FilterChip(
                  label: Text(keyLabel(m)),
                  selected: mods.contains(m),
                  onSelected: (on) => setState(() => on ? mods.add(m) : mods.remove(m)),
                ),
            ]),
            const SizedBox(height: 8),
            DropdownButton<String>(
              value: key,
              hint: const Text('Key'),
              menuMaxHeight: 400,
              items: [for (final k in shortcutKeys) DropdownMenuItem(value: k, child: Text(keyLabel(k)))],
              onChanged: (k) => setState(() => key = k),
            ),
            const SizedBox(height: 8),
            TextField(controller: label, decoration: const InputDecoration(labelText: 'Label (optional)')),
            const SizedBox(height: 16),
            Text(combo == null ? 'Pick a key' : comboLabel(combo), style: mono(t.titleMedium!)),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: combo == null
                  ? null
                  : () => Navigator.pop(context, KeysTile(combo, label.text.trim().isEmpty ? comboLabel(combo) : label.text.trim())),
              child: const Text('Add shortcut'),
            ),
          ]),
        ),
      ]),
    );
  }
}
