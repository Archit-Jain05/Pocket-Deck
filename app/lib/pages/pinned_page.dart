import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../edit/pick_apps.dart';
import '../layout.dart';
import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'tile.dart';

/// Apps picked from the laptop's list. A tap opens one.
class PinnedPage extends StatefulWidget {
  const PinnedPage({super.key, required this.session, required this.page, required this.onChanged});
  final Session session;
  final DeckPage page;
  final ValueChanged<DeckPage> onChanged;

  @override
  State<PinnedPage> createState() => _PinnedPageState();
}

class _PinnedPageState extends State<PinnedPage> {
  @override
  void initState() {
    super.initState();
    if (widget.session.apps.value.isEmpty) widget.session.send(const AppsGet());
  }

  Future<void> edit() async {
    final pinned = [for (final t in widget.page.tiles) if (t is AppTile) t];
    final ids = await pickApps(context, widget.session, [for (final t in pinned) t.appId]);
    if (ids == null || !mounted) return;
    final names = {for (final t in pinned) t.appId: t.name, for (final a in widget.session.apps.value) a.id: a.name};
    setState(() => widget.page.tiles = [for (final id in ids) AppTile(id, names[id] ?? '')]);
    widget.onChanged(widget.page);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: widget.session.apps,
        builder: (context, apps, _) {
          final byId = {for (final a in apps) a.id: a};
          return DeckGrid(children: [
            for (final t in widget.page.tiles)
              if (t is AppTile)
                switch (byId[t.appId]) {
                  final app? => DeckTile(
                      key: ValueKey(t.appId),
                      icon: LaptopIcon(session: widget.session, iconKey: app.icon),
                      label: app.name,
                      onTap: () => widget.session.send(Launch(t.appId)),
                      onLongPress: edit,
                    ),
                  // Not listed yet: show it as pinned; the laptop checks the id.
                  null when apps.isEmpty => DeckTile(
                      key: ValueKey(t.appId),
                      icon: const Icon(LucideIcons.appWindow, size: 32, color: C.muted),
                      label: t.name,
                      onTap: () => widget.session.send(Launch(t.appId)),
                      onLongPress: edit,
                    ),
                  null => DeckTile(
                      key: ValueKey(t.appId),
                      icon: const Icon(LucideIcons.circleSlash, size: 32, color: C.muted),
                      label: '${t.name} · not on the laptop',
                      dim: true,
                      onLongPress: edit,
                    ),
                },
            // Ten apps fill the page; then a long press on any of them edits.
            if (widget.page.tiles.length < DeckGrid.slots)
              DeckTile(
                icon: const Icon(LucideIcons.pencil, size: 32, color: C.accent),
                label: widget.page.tiles.isEmpty ? 'Pin apps' : 'Edit',
                onTap: edit,
              ),
          ]);
        },
      );
}
