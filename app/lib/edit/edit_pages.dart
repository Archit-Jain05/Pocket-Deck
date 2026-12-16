import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../layout.dart';
import '../look/look.dart';
import '../sync.dart';
import 'about_page.dart';
import 'account_page.dart';

IconData kindIcon(PageKind k) => switch (k) {
      PageKind.pinned => LucideIcons.pin,
      PageKind.windows => LucideIcons.appWindow,
      PageKind.stats => LucideIcons.gauge,
      PageKind.custom => LucideIcons.layoutGrid,
      PageKind.workflows => LucideIcons.zap,
      PageKind.clock => LucideIcons.clock,
      PageKind.system => LucideIcons.slidersHorizontal,
      PageKind.media => LucideIcons.music,
      PageKind.aiLimits => LucideIcons.sparkles,
      PageKind.batteries => LucideIcons.batteryMedium,
      PageKind.todo => LucideIcons.listTodo,
      PageKind.claude => LucideIcons.squareTerminal,
      PageKind.github => LucideIcons.gitBranch,
      PageKind.buds => LucideIcons.headphones,
      PageKind.server => LucideIcons.server,
      PageKind.keyboard => LucideIcons.keyboard,
      PageKind.game => LucideIcons.gamepad2,
    };

String kindName(PageKind k) => switch (k) {
      PageKind.pinned => 'Pinned apps',
      PageKind.windows => 'Taskbar',
      PageKind.stats => 'Game stats',
      PageKind.custom => 'Buttons',
      PageKind.workflows => 'Workflows',
      PageKind.clock => 'Clock',
      PageKind.system => 'System controls',
      PageKind.media => 'Media player',
      PageKind.aiLimits => 'AI limits',
      PageKind.batteries => 'Batteries',
      PageKind.todo => 'To Do',
      PageKind.claude => 'Claude Code',
      PageKind.github => 'GitHub',
      PageKind.buds => 'Buds',
      PageKind.server => 'Server',
      PageKind.keyboard => 'Keyboard',
      PageKind.game => 'Cat Hop',
    };

/// Add, rename, reorder, hide and remove pages. The stats and media pages can
/// be hidden but not removed. One page besides Now playing always shows. Works on a copy: null if left without Done.
/// [appLabels] (if given) is the "Show app names on pinned tiles" switch;
/// [onSettingChanged] is called after each flip so it can be saved.
Future<Layout?> editPages(BuildContext context, Layout layout, {ValueNotifier<bool>? appLabels, VoidCallback? onSettingChanged, Sync? sync}) =>
    Navigator.of(context).push<Layout>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => _EditPages(layout, appLabels, onSettingChanged, sync)),
    );

class _EditPages extends StatefulWidget {
  const _EditPages(this.layout, this.appLabels, this.onSettingChanged, this.sync);
  final Layout layout;
  final ValueNotifier<bool>? appLabels;
  final VoidCallback? onSettingChanged;
  final Sync? sync;

  @override
  State<_EditPages> createState() => _EditPagesState();
}

class _EditPagesState extends State<_EditPages> {
  late final pages = [for (final p in widget.layout.pages) DeckPage(id: p.id, kind: p.kind, title: p.title, tiles: [...p.tiles], hidden: p.hidden)];

  bool _lastShowing(DeckPage p) => p.kind != PageKind.media && !p.hidden && pages.where((q) => q.kind != PageKind.media && !q.hidden).length == 1;

  Future<void> add() async {
    final kind = await showModalBottomSheet<PageKind>(
      context: context,
      backgroundColor: C.surface,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        // Three columns, so every kind fits a phone on its side.
        child: SingleChildScrollView(
          child: LayoutBuilder(
            builder: (context, box) => Wrap(children: [
              for (final k in [PageKind.pinned, PageKind.windows, PageKind.custom, PageKind.workflows, PageKind.clock, PageKind.system, PageKind.aiLimits, PageKind.batteries, PageKind.todo, PageKind.claude, PageKind.github, PageKind.buds, PageKind.server, PageKind.keyboard, PageKind.game])
                SizedBox(
                  width: box.maxWidth / 3,
                  child: ListTile(leading: Icon(kindIcon(k)), title: Text(kindName(k)), onTap: () => Navigator.pop(context, k)),
                ),
            ]),
          ),
        ),
      ),
    );
    if (kind == null) return;
    // ahead of Now playing while that is still at the end, where new decks have it
    final at = pages.isNotEmpty && pages.last.kind == PageKind.media ? pages.length - 1 : pages.length;
    setState(() => pages.insert(at, DeckPage(id: DeckPage.newId(), kind: kind, title: kindName(kind))));
  }

  Future<void> rename(DeckPage p) async {
    final text = TextEditingController(text: p.title);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Rename page'),
        content: TextField(controller: text, autofocus: true, onSubmitted: (v) => Navigator.pop(context, v)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, text.text), child: const Text('Save')),
        ],
      ),
    );
    if (name != null && name.trim().isNotEmpty) setState(() => p.title = name.trim());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(
          backgroundColor: C.bg,
          title: const Text('Pages'),
          actions: [TextButton(onPressed: () => Navigator.pop(context, Layout(pages)), child: const Text('Done'))],
        ),
        body: ReorderableListView(
          padding: const EdgeInsets.only(bottom: 32),
          header: widget.appLabels == null
              ? null
              : ValueListenableBuilder(
                  valueListenable: widget.appLabels!,
                  builder: (context, on, _) => SwitchListTile(
                    title: const Text('Show app names on pinned tiles'),
                    subtitle: const Text('Off: bigger icons, no names', style: TextStyle(color: C.muted)),
                    value: on,
                    onChanged: (v) {
                      widget.appLabels!.value = v;
                      widget.onSettingChanged?.call();
                    },
                  ),
                ),
          onReorderItem: (from, to) => setState(() => pages.insert(to, pages.removeAt(from))),
          footer: Column(children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: TextButton.icon(onPressed: add, icon: const Icon(LucideIcons.plus), label: const Text('Add page')),
            ),
            if (widget.sync case final sync?)
              ListTile(
                leading: const Icon(LucideIcons.cloud),
                title: const Text('Account and leaderboard'),
                subtitle: const Text('Optional: sync settings, Cat Hop scores'),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AccountPage(sync: sync))),
              ),
            ListTile(
              leading: const Icon(LucideIcons.shieldCheck),
              title: const Text('Privacy and about'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AboutPage(store: widget.sync?.store))),
            ),
          ]),
          children: [
            for (final p in pages)
              ListTile(
                key: ValueKey(p.id),
                leading: Icon(kindIcon(p.kind), color: C.accent),
                title: Text(p.title),
                subtitle: Text(p.hidden ? 'Hidden' : p.kind == PageKind.media ? 'Shows here while something is playing' : kindName(p.kind), style: const TextStyle(color: C.muted)),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    tooltip: '${p.hidden ? 'Show' : 'Hide'} ${p.title}',
                    icon: Icon(p.hidden ? LucideIcons.eyeOff : LucideIcons.eye),
                    onPressed: _lastShowing(p) ? null : () => setState(() => p.hidden = !p.hidden),
                  ),
                  IconButton(tooltip: 'Rename ${p.title}', icon: const Icon(LucideIcons.pencil), onPressed: () => rename(p)),
                  if (p.kind != PageKind.stats && p.kind != PageKind.media)
                    IconButton(tooltip: 'Remove ${p.title}', icon: const Icon(LucideIcons.trash2), onPressed: _lastShowing(p) ? null : () => setState(() => pages.remove(p))),
                ]),
              ),
          ],
        ),
      );
}
