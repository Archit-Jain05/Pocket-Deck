import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../edit/add_tile.dart';
import '../layout.dart';
import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'cdj_fader.dart';
import 'tile.dart';

/// A page of the user's own buttons: media, volume and shortcuts.
/// Long-press a button to move or remove it.
class CustomPage extends StatefulWidget {
  const CustomPage({super.key, required this.session, required this.page, required this.onChanged});
  final Session session;
  final DeckPage page;
  final ValueChanged<DeckPage> onChanged;

  @override
  State<CustomPage> createState() => _CustomPageState();
}

class _CustomPageState extends State<CustomPage> {
  List<Tile> get tiles => widget.page.tiles;

  void change(VoidCallback f) {
    setState(f);
    widget.onChanged(widget.page);
  }

  Future<void> add() async {
    final t = await addTile(context);
    if (t != null && mounted) change(() => tiles.add(t));
  }

  Future<void> manage(int i) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: C.surface,
      builder: (context) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (i > 0) ListTile(leading: const Icon(LucideIcons.arrowLeft), title: const Text('Move earlier'), onTap: () => Navigator.pop(context, 'earlier')),
          if (i < tiles.length - 1) ListTile(leading: const Icon(LucideIcons.arrowRight), title: const Text('Move later'), onTap: () => Navigator.pop(context, 'later')),
          ListTile(leading: const Icon(LucideIcons.trash2, color: C.error), title: const Text('Remove'), onTap: () => Navigator.pop(context, 'remove')),
        ]),
      ),
    );
    if (!mounted) return;
    switch (action) {
      case 'earlier':
        change(() => tiles.insert(i - 1, tiles.removeAt(i)));
      case 'later':
        change(() => tiles.insert(i + 1, tiles.removeAt(i)));
      case 'remove':
        change(() => tiles.removeAt(i));
    }
  }

  Widget _tile(int i, Tile t) {
    final s = widget.session;
    Widget glyph(IconData icon) => Icon(icon, size: 32, color: C.accent);
    return switch (t) {
      MediaTile(:final op) => DeckTile(icon: glyph(mediaIcon(op)), label: mediaOps[op] ?? op, onTap: () => s.send(Media(op)), onLongPress: () => manage(i)),
      VolumeTile(op: 'slider') => Wide(child: VolumeSlider(session: s, onLongPress: () => manage(i))),
      VolumeTile(:final op) => DeckTile(icon: glyph(volumeIcon(op)), label: volumeOps[op] ?? op, onTap: () => s.send(VolumeCmd(op: op)), onLongPress: () => manage(i)),
      KeysTile(:final combo, :final label) => DeckTile(icon: glyph(LucideIcons.keyboard), label: label, onTap: () => s.send(Keys(combo)), onLongPress: () => manage(i)),
      AppTile(:final appId, :final name) => DeckTile(icon: glyph(LucideIcons.appWindow), label: name, onTap: () => s.send(Launch(appId)), onLongPress: () => manage(i)),
      EmptyTile() || WorkflowTile() => const SizedBox.shrink(), // other pages' tiles; never on a buttons page
    };
  }

  @override
  Widget build(BuildContext context) {
    final buttons = [for (final (i, t) in tiles.indexed) _tile(i, t)];
    return DeckGrid(children: [
      ...buttons,
      // Only while there's a free cell (the volume slider takes two).
      if (DeckGrid.cellsFor(buttons) < DeckGrid.slots)
        DeckTile(icon: const Icon(LucideIcons.plus, size: 32, color: C.muted), label: 'Add a button', onTap: add),
    ]);
  }
}

/// The laptop's master volume. Follows the laptop, and while dragging
/// sends the level at most every 100 ms, ending on the exact last value.
class VolumeSlider extends StatefulWidget {
  const VolumeSlider({super.key, required this.session, this.onLongPress, this.vertical = false});
  final Session session;
  final VoidCallback? onLongPress;

  /// A tall deck panel: the figure on top, an upright CDJ-style fader, mute at
  /// the bottom.
  final bool vertical;

  @override
  State<VolumeSlider> createState() => _VolumeSliderState();
}

class _VolumeSliderState extends State<VolumeSlider> {
  static const _every = Duration(milliseconds: 100);
  late double shown = widget.session.volume.value?.level ?? 0;
  var dragging = false;
  Timer? _gate;
  double? _pending;

  @override
  void initState() {
    super.initState();
    widget.session.volume.addListener(_follow);
  }

  @override
  void dispose() {
    widget.session.volume.removeListener(_follow);
    _gate?.cancel();
    super.dispose();
  }

  void _follow() {
    final v = widget.session.volume.value;
    if (v != null && !dragging) setState(() => shown = v.level);
  }

  void _send(double v) => widget.session.send(VolumeCmd(op: 'set', level: v));

  void _changed(double v) {
    setState(() {
      dragging = true;
      shown = v;
    });
    if (_gate == null) {
      _send(v);
      _gate = Timer(_every, _flush);
    } else {
      _pending = v;
    }
  }

  void _flush() {
    _gate = null;
    final p = _pending;
    if (p == null) return;
    _pending = null;
    _send(p);
    _gate = Timer(_every, _flush);
  }

  void _ended(double v) {
    dragging = false;
    _pending = v;
    if (_gate == null) _flush();
  }

  @override
  Widget build(BuildContext context) {
    final muted = widget.session.volume.value?.muted ?? false;
    final text = Theme.of(context).textTheme.bodyMedium!;
    final mute = IconButton(
      tooltip: muted ? 'Unmute' : 'Mute',
      icon: Icon(muted ? LucideIcons.volumeX : LucideIcons.volume2, color: muted ? C.error : C.accent),
      onPressed: () {
        widget.session.send(const VolumeCmd(op: 'mute'));
      },
    );
    final figure = Text('${(shown * 100).round()}%', maxLines: 1, style: mono(text));
    final slider = Slider(value: shown.clamp(0, 1), onChangeStart: (_) => buzz(), onChanged: _changed, onChangeEnd: _ended);
    if (widget.vertical) {
      return DecoratedBox(
        // matte, like the deck's face plate
        decoration: BoxDecoration(
          gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF1B1D21), Color(0xFF0C0D0F)]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF2C2F35)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(children: [
            Text('VOLUME', maxLines: 1, textScaler: TextScaler.noScaling, style: mono(text).copyWith(fontSize: 11, letterSpacing: 1.5, color: C.muted)),
            figure,
            const SizedBox(height: 8),
            Expanded(child: CdjFader(centred: (shown * 100).round() == 50, slider: slider)),
            mute,
          ]),
        ),
      );
    }
    return GestureDetector(
      onLongPress: widget.onLongPress == null
          ? null
          : () {
              buzz();
              widget.onLongPress!();
            },
      child: Glass(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 16, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              mute,
              Expanded(child: Text('Volume', maxLines: 1, overflow: TextOverflow.ellipsis, style: text)),
              figure,
            ]),
            Expanded(child: slider),
          ]),
        ),
      ),
    );
  }
}
