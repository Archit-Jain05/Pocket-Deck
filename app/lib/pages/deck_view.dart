import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../edit/edit_pages.dart';
import '../game_switch.dart';
import '../layout.dart';
import '../look/look.dart';
import '../playback.dart';
import '../protocol/msg.dart';
import '../session.dart';
import 'claude_page.dart';
import 'clock_page.dart';
import 'ai_limits_page.dart';
import 'batteries_page.dart';
import 'custom_page.dart';
import 'github_page.dart';
import 'media_page.dart';
import 'pinned_page.dart';
import 'stats_page.dart';
import 'trackpad.dart';
import 'system_page.dart';
import 'todo_page.dart';
import 'windows_page.dart';
import 'workflows_page.dart';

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
  late Layout layout = widget.layout..addMediaPage();
  final _switch = GameSwitch();
  final _mediaSwitch = GameSwitch(); // the same idea; a running game comes first
  late final _playback = Playback(onStart: _mediaStarted, onStop: _mediaStopped);
  var _jumping = false; // a page change of ours, not the user's
  var _mediaShown = false;
  var _movedInGame = false;
  var _mediaOwed = false; // media should have the screen once the game ends
  var _subscribed = false; // what the laptop was last told

  /// The pinned page's edit mode (the title bar's small pencil); off when you swipe away.
  final pinnedEditing = ValueNotifier(false);
  int? _gamePid;

  /// The pages to swipe between: Now playing (the last) only while something plays.
  List<DeckPage> get _shown => _mediaShown ? layout.pages : layout.pages.sublist(0, layout.pages.length - 1);

  Session get session => widget.session;
  bool get _gameOn => session.game.value?.state == 'started';

  @override
  void initState() {
    super.initState();
    session.game.addListener(_onGame);
    session.state.addListener(_onState);
    session.media.addListener(_onMedia);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onGame();
      _onMedia();
    });
  }

  /// Moves to a page without the user swiping (the game and media switches use this).
  void jumpTo(int index) {
    final last = _shown.length - 1;
    if (index < 0 || last < 0 || !_controller.hasClients) return;
    _jumping = true;
    _controller.jumpToPage(math.min(index, last)); // past the end: that page has gone
    _jumping = false;
  }

  void _onMedia() {
    if (mounted) _playback.update(session.media.value?.state ?? 'stopped');
  }

  void _mediaStarted() {
    setState(() => _mediaShown = true);
    // The new page can only be jumped to once it's built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_playback.on) return;
      _measure();
      _goToMedia();
    });
  }

  /// A PageView doesn't measure itself again when a page away from the one on
  /// screen comes or goes, so the scroll position is told how long it is now.
  void _measure() {
    if (!_controller.hasClients) return;
    final position = _controller.position;
    position.applyContentDimensions(0, math.max(0, _shown.length - 1) * position.viewportDimension);
  }

  void _goToMedia() {
    if (_gamePid != null) {
      _mediaOwed = true;
      return;
    }
    if (_mediaSwitch.started(current: page.value, statsIndex: layout.mediaIndex) case final to?) jumpTo(to);
  }

  void _mediaStopped() {
    final back = _mediaSwitch.ended(current: page.value);
    final media = _shown.length - 1;
    // Leave the page before it goes.
    if (back != null) {
      jumpTo(back);
    } else if (page.value == media) {
      jumpTo(media - 1);
    }
    setState(() => _mediaShown = false);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measure();
    });
  }

  void _onGame() {
    final g = session.game.value;
    if (g == null || !mounted) return;
    if (g.state == 'started' && g.pid != _gamePid) {
      _gamePid = g.pid;
      _movedInGame = false;
      // Taking over from media: the game goes back to where media would have.
      final under = _mediaSwitch.ended(current: page.value);
      _mediaOwed = under != null;
      jumpTo(_switch.started(current: under ?? page.value, statsIndex: layout.statsIndex) ?? layout.statsIndex);
    } else if (g.state == 'ended' && _gamePid != null) {
      _gamePid = null;
      if (_switch.ended(current: page.value) case final to?) jumpTo(to);
      if (_mediaOwed && _playback.on && !_movedInGame) _goToMedia();
    }
    _syncStats();
  }

  /// After a reconnect the laptop has forgotten the subscription: say it again.
  void _onState() {
    if (session.state.value != LinkState.connected) return;
    _subscribed = false;
    _syncStats();
  }

  /// Stats only while the stats page is showing or a game is on.
  void _syncStats() {
    final want = page.value == layout.statsIndex || _gameOn;
    if (want == _subscribed) return;
    _subscribed = want;
    session.send(StatsSub(want));
  }

  void _onPage(int i) {
    page.value = i;
    pinnedEditing.value = false;
    if (!_jumping) {
      _switch.userMoved(i);
      _mediaSwitch.userMoved(i);
      _movedInGame = true;
    }
    _syncStats();
  }

  void _save() {
    widget.session.store.layout = layout;
    widget.session.store.save();
  }

  Future<void> _editPages() async {
    final edited = await editPages(context, layout, appLabels: session.store.showAppLabels, onSettingChanged: () => session.store.save());
    if (edited == null || !mounted) return;
    setState(() => layout = edited..addMediaPage());
    final last = math.max(0, _shown.length - 1);
    if (page.value > last) _controller.jumpToPage(last);
    page.value = math.min(page.value, last);
    _save();
  }

  Widget _page(DeckPage p) => switch (p.kind) {
        PageKind.pinned => PinnedPage(key: ValueKey(p.id), session: widget.session, page: p, onChanged: (_) => _save(), editing: pinnedEditing),
        PageKind.windows => WindowsPage(key: ValueKey(p.id), session: widget.session),
        PageKind.stats => StatsPage(key: ValueKey(p.id), session: widget.session),
        PageKind.custom => CustomPage(key: ValueKey(p.id), session: widget.session, page: p, onChanged: (_) => _save()),
        PageKind.workflows => WorkflowsPage(key: ValueKey(p.id), session: widget.session, page: p, onChanged: (_) => _save()),
        PageKind.clock => ClockPage(key: ValueKey(p.id), session: widget.session),
        PageKind.system => SystemPage(key: ValueKey(p.id), session: widget.session),
        PageKind.media => MediaPage(key: ValueKey(p.id), session: widget.session),
        PageKind.aiLimits => AiLimitsPage(key: ValueKey(p.id), session: widget.session),
        PageKind.batteries => BatteriesPage(key: ValueKey(p.id), session: widget.session),
        PageKind.todo => TodoPage(key: ValueKey(p.id), session: widget.session),
        PageKind.claude => ClaudePage(key: ValueKey(p.id), session: widget.session),
        PageKind.github => GitHubPage(key: ValueKey(p.id), session: widget.session),
      };

  /// One of the title bar's shortcuts: tap to go straight to that page.
  Widget _pageIcon(DeckPage p, int index, {required double width, required bool selected}) => Tooltip(
        message: 'Go to ${p.title}',
        triggerMode: TooltipTriggerMode.manual,
        child: Semantics(
          button: true,
          selected: selected,
          child: InkResponse(
            radius: 24,
            onTap: () {
              _controller.jumpToPage(index); // yours, so the switches leave you there
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: width,
              height: 32,
              decoration: BoxDecoration(color: C.accent.withValues(alpha: selected ? 0.24 : 0), borderRadius: BorderRadius.circular(8)),
              child: Icon(kindIcon(p.kind), size: 18, color: selected ? C.text : C.muted),
            ),
          ),
        ),
      );

  /// The button that folds the page icons out along the title bar, and back.
  /// The icons are sized once, to the room there is, and then only uncovered,
  /// so nothing moves while they unfold.
  Widget _pageBar(List<DeckPage> shown, int at) => ValueListenableBuilder(
        valueListenable: session.store.pagesOpen,
        builder: (context, open, _) => Row(children: [
          IconButton(
            tooltip: open ? 'Hide pages' : 'Show pages',
            style: roundButton(),
            icon: Icon(open ? LucideIcons.chevronLeft : LucideIcons.chevronRight, size: 20),
            onPressed: () {
              session.store.pagesOpen.value = !open;
              session.store.save();
            },
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, room) {
                final width = math.min(32.0, room.maxWidth / math.max(1, shown.length));
                return TweenAnimationBuilder<double>(
                  tween: Tween(end: open ? 1 : 0),
                  duration: const Duration(milliseconds: 200),
                  curve: Curves.easeOut,
                  builder: (context, out, _) => out == 0
                      ? const SizedBox(height: 40)
                      : ClipRect(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            widthFactor: out,
                            child: SizedBox(
                              height: 40,
                              child: Row(mainAxisSize: MainAxisSize.min, children: [
                                for (var i = 0; i < shown.length; i++) _pageIcon(shown[i], i, width: width, selected: i == at),
                              ]),
                            ),
                          ),
                        ),
                );
              },
            ),
          ),
        ]),
      );

  @override
  void dispose() {
    session.game.removeListener(_onGame);
    session.state.removeListener(_onState);
    session.media.removeListener(_onMedia);
    _playback.dispose();
    _controller.dispose();
    page.dispose();
    pinnedEditing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      // One slim bar on top (page icons · title · buttons), so the tiles get the height.
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: ValueListenableBuilder(
            valueListenable: page,
            builder: (context, at, _) {
              final shown = _shown;
              final current = at < shown.length ? shown[at] : null;
              return Row(children: [
                Expanded(child: _pageBar(shown, at)),
                Text(current?.title ?? '', style: t.titleLarge, overflow: TextOverflow.ellipsis),
                Expanded(
                  child: Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, child: Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                    if (current?.kind == PageKind.pinned)
                      ValueListenableBuilder(
                        valueListenable: pinnedEditing,
                        builder: (context, editing, _) => IconButton(
                          tooltip: editing ? 'Done editing' : 'Edit pinned apps',
                          style: roundButton().copyWith(
                            fixedSize: const WidgetStatePropertyAll(Size.square(32)),
                            minimumSize: const WidgetStatePropertyAll(Size.square(32)),
                          ),
                          padding: EdgeInsets.zero,
                          icon: Icon(editing ? LucideIcons.check : LucideIcons.pencil, size: 16, color: editing ? C.accent : C.text),
                          onPressed: () {
                            pinnedEditing.value = !editing;
                          },
                        ),
                      ),
                    IconButton(
                      tooltip: 'Trackpad',
                      style: roundButton(),
                      icon: const Icon(LucideIcons.mouse, size: 20),
                      onPressed: () {
                        Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrackpadScreen(session: session)));
                      },
                    ),
                    IconButton(tooltip: 'Edit pages', style: roundButton(), icon: const Icon(LucideIcons.layoutGrid, size: 20), onPressed: () {
                      _editPages();
                    }),
                    ValueListenableBuilder(
                      valueListenable: session.store.stayBright,
                      builder: (context, locked, _) => IconButton(
                        tooltip: locked ? 'Let the screen dim' : 'Keep the screen bright',
                        style: roundButton(),
                        icon: Icon(locked ? LucideIcons.lock : LucideIcons.lockOpen, size: 20, color: locked ? C.accent : C.text),
                        onPressed: () {
                          session.store.stayBright.value = !locked;
                          session.store.save();
                        },
                      ),
                    ),
                  ]))),
                ),
              ]);
            },
          ),
        ),
        Expanded(
          child: PageView(
            controller: _controller,
            onPageChanged: _onPage,
            children: [for (final p in _shown) _page(p)],
          ),
        ),
      ]),
    );
  }
}
