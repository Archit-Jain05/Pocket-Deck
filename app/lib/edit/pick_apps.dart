import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../pages/tile.dart';
import '../protocol/msg.dart';
import '../session.dart';

/// Picks one app from the laptop's list. Null if cancelled.
Future<AppItem?> pickApp(BuildContext context, Session session) => Navigator.of(context).push<AppItem>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _PickApp(session: session)),
    );

class _PickApp extends StatefulWidget {
  const _PickApp({required this.session});
  final Session session;

  @override
  State<_PickApp> createState() => _PickAppState();
}

class _PickAppState extends State<_PickApp> {
  var query = '';

  @override
  void initState() {
    super.initState();
    widget.session.send(const AppsGet()); // always fresh: apps installed since show up
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(
          backgroundColor: C.bg,
          title: const Text('Pin an app'),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(56),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                decoration: const InputDecoration(prefixIcon: Icon(LucideIcons.search), hintText: 'Search the laptop’s apps', isDense: true),
                onChanged: (q) => setState(() => query = q.trim().toLowerCase()),
              ),
            ),
          ),
        ),
        body: ValueListenableBuilder(
          valueListenable: widget.session.apps,
          builder: (context, apps, _) {
            if (apps.isEmpty) return const EmptyNote('Waiting for the laptop’s apps…');
            final shown = [for (final a in apps) if (a.name.toLowerCase().contains(query)) a];
            return ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) {
                final a = shown[i];
                return ListTile(
                  leading: SizedBox.square(dimension: 40, child: LaptopIcon(session: widget.session, iconKey: a.icon)),
                  title: Text(a.name),
                  onTap: () => Navigator.pop(context, a),
                );
              },
            );
          },
        ),
      );
}
