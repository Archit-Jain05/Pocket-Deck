import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../pages/tile.dart';
import '../protocol/msg.dart';
import '../session.dart';

/// Picks apps from the laptop's list, in the order tapped. Null if cancelled.
Future<List<String>?> pickApps(BuildContext context, Session session, List<String> chosen) => Navigator.of(context).push<List<String>>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _PickApps(session: session, chosen: chosen)),
    );

class _PickApps extends StatefulWidget {
  const _PickApps({required this.session, required this.chosen});
  final Session session;
  final List<String> chosen;

  @override
  State<_PickApps> createState() => _PickAppsState();
}

class _PickAppsState extends State<_PickApps> {
  late final picked = [...widget.chosen];
  var query = '';

  @override
  void initState() {
    super.initState();
    if (widget.session.apps.value.isEmpty) widget.session.send(const AppsGet());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(
          backgroundColor: C.bg,
          title: Text('Pin apps · ${picked.length} of ${DeckGrid.slots}'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, picked), child: const Text('Done'))],
        ),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.search), hintText: 'Search the laptop’s apps'),
              onChanged: (q) => setState(() => query = q.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: ValueListenableBuilder(
              valueListenable: widget.session.apps,
              builder: (context, apps, _) {
                if (apps.isEmpty) return const EmptyNote('Waiting for the laptop’s apps…');
                final shown = [for (final a in apps) if (a.name.toLowerCase().contains(query)) a];
                return ListView.builder(
                  itemCount: shown.length,
                  itemBuilder: (context, i) {
                    final a = shown[i];
                    final at = picked.indexOf(a.id);
                    return ListTile(
                      leading: SizedBox.square(dimension: 40, child: LaptopIcon(session: widget.session, iconKey: a.icon)),
                      title: Text(a.name),
                      trailing: at < 0
                          ? const Icon(LucideIcons.circle, color: C.muted)
                          : CircleAvatar(radius: 12, backgroundColor: C.accent, child: Text('${at + 1}', style: const TextStyle(color: C.onAccent, fontSize: 12))),
                      onTap: () {
                        if (at < 0 && picked.length >= DeckGrid.slots) {
                          ScaffoldMessenger.of(context)
                            ..clearSnackBars()
                            ..showSnackBar(SnackBar(content: Text('A page holds ${DeckGrid.slots} apps. Untick one first.')));
                          return;
                        }
                        setState(() => at < 0 ? picked.add(a.id) : picked.remove(a.id));
                      },
                    );
                  },
                );
              },
            ),
          ),
        ]),
      );
}
