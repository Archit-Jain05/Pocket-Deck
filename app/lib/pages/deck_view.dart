import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../edit/edit_pages.dart';
import '../layout.dart';
import '../look/look.dart';
import '../session.dart';
import 'custom_page.dart';
import 'pinned_page.dart';
import 'tile.dart';
import 'windows_page.dart';

/// The deck: the layout's pages to swipe between, a title bar, and dots
/// showing where you are. Every change to the layout is saved.
class DeckView extends StatefulWidget {
  const DeckView({super.key, required this.session, required this.layout});
  final Session session;
  final Layout layout;

  @override
  State<DeckView> createState() => DeckViewState();
}

class DeckViewState extends State<DeckView> {
  final _controller = PageController();
  final page = ValueNotifier(0);
  late Layout layout = widget.layout;

  /// Moves to a page without the user swiping (the game switch uses this).
  void jumpTo(int index) {
    if (index < 0 || index >= layout.pages.length || !_controller.hasClients) return;
    _controller.animateToPage(index, duration: const Duration(milliseconds: 280), curve: Curves.easeOutCubic);
  }

  void _save() {
    widget.session.store.layout = layout;
    widget.session.store.save();
  }

  Future<void> _editPages() async {
    final edited = await editPages(context, layout);
    if (edited == null || !mounted) return;
    setState(() => layout = edited);
    final last = math.max(0, layout.pages.length - 1);
    if (page.value > last) _controller.jumpToPage(last);
    page.value = math.min(page.value, last);
    _save();
  }

  Widget _page(DeckPage p) => switch (p.kind) {
        PageKind.pinned => PinnedPage(key: ValueKey(p.id), session: widget.session, page: p, onChanged: (_) => _save()),
        PageKind.windows => WindowsPage(key: ValueKey(p.id), session: widget.session),
        PageKind.stats => EmptyNote(p.title, key: ValueKey(p.id)), // Task 15
        PageKind.custom => CustomPage(key: ValueKey(p.id), session: widget.session, page: p, onChanged: (_) => _save()),
      };

  @override
  void dispose() {
    _controller.dispose();
    page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
          child: Row(children: [
            Expanded(
              child: ValueListenableBuilder(
                valueListenable: page,
                builder: (context, at, _) => Text(
                  at < layout.pages.length ? layout.pages[at].title : '',
                  style: t.titleLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            IconButton(tooltip: 'Edit pages', style: roundButton(), icon: const Icon(LucideIcons.layoutGrid, size: 20), onPressed: _editPages),
          ]),
        ),
        Expanded(
          child: PageView(
            controller: _controller,
            onPageChanged: (i) => page.value = i,
            children: [for (final p in layout.pages) _page(p)],
          ),
        ),
        Tooltip(
          message: 'Pages',
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onLongPress: _editPages,
            child: SizedBox(
              height: 40,
              child: ValueListenableBuilder(
                valueListenable: page,
                builder: (context, at, _) => Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
                  for (var i = 0; i < layout.pages.length; i++)
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: i == at ? 16 : 8,
                      height: 8,
                      decoration: BoxDecoration(color: i == at ? C.text : C.muted.withValues(alpha: 0.4), borderRadius: BorderRadius.circular(4)),
                    ),
                ]),
              ),
            ),
          ),
        ),
      ]),
    );
  }
}
