import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
import 'buds_page.dart';
import 'server_page.dart';
import 'game_page.dart';
import 'github_page.dart';
import 'keyboard_page.dart';
import 'media_page.dart';
import 'page_wheel.dart';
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
  // The pages go round without end: the pager counts on from a long way in, and a
  // page's place is its count modulo the number of pages. [page] is that place.
  static const _loops = 1000;
  late var _controller = PageController(initialPage: _raw(0));
  int get _n => math.max(1, _shown.length);
  int _raw(int place) => _n * _loops + place;
  int get _rawNow => _controller.hasClients && _controller.position.hasPixels
      ? _controller.page!.round()
      : _raw(page.value);
  final page = ValueNotifier(0);
  late Layout layout = widget.layout..addMediaPage();
  final _switch = GameSwitch();
  final _mediaSwitch =
      GameSwitch(); // the same idea; a running game comes first
  late final _playback = Playback(
    onStart: _mediaStarted,
    onStop: _mediaStopped,
  );
  var _jumping = false; // a page change of ours, not the user's
  var _movedInGame = false;
  var _mediaOwed = false; // media should have the screen once the game ends
  var _subscribed = false; // what the laptop was last told

  /// The pinned page's edit mode (the title bar's small pencil); off when you swipe away.
  final pinnedEditing = ValueNotifier(false);
  int? _gamePid;

  /// The pages to swipe between: those not hidden. Now playing is there only
  /// while the laptop has a media session: playing or paused, in any player.
  List<DeckPage> get _shown => _shownWith(_mediaActive);

  List<DeckPage> _shownWith(bool media) => [
        for (final p in layout.pages)
          if (!p.hidden && (media || p.kind != PageKind.media)) p,
      ];

  /// Where the page of this kind is on the deck now; -1 if it isn't.
  int _placeOf(PageKind kind) => _shown.indexWhere((p) => p.kind == kind);

  /// Whether the laptop has a media session at all (a closed player leaves none),
  /// or had one a moment ago: a player between tracks can drop it briefly.
  bool get _mediaActive {
    final m = session.media.value;
    return _playback.on ||
        (m != null &&
            (m.state != 'stopped' || m.app.isNotEmpty || m.title.isNotEmpty));
  }

  var _mediaWas = false;

  Session get session => widget.session;
  bool get _gameOn => session.game.value?.state == 'started';

  @override
  void initState() {
    super.initState();
    session.game.addListener(_onGame);
    session.state.addListener(_onState);
    session.media.addListener(_onMedia);
    session.store.clockFace.addListener(_syncStats);
    _keys.setMethodCallHandler(_onKey);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _onGame();
      _onMedia();
    });
  }

  bool get _onClock {
    final shown = _shown, at = page.value;
    return at < shown.length && shown[at].kind == PageKind.clock;
  }

  /// The phone's volume keys, while the app is open: a page back or on (MainActivity.kt).
  static const _keys = MethodChannel('deck/keys');

  Future<void> _onKey(MethodCall call) async {
    if (call.method != 'page' || !mounted || !_controller.hasClients) return;
    // the page dial, if it is open, takes the keys
    if (dialKeys.value case final turn?) return turn(call.arguments as int);
    final to = _rawNow + (call.arguments as int);
    buzz();
    // yours, as a swipe would be: the switches leave you there
    await _controller.animateToPage(
      to,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  /// Moves to a page without the user swiping (the game and media switches use this).
  void jumpTo(int index) {
    final last = _shown.length - 1;
    if (index < 0 || last < 0 || !_controller.hasClients) return;
    _jumping = true;
    _controller.jumpToPage(
      _rawNow - _rawNow % _n + math.min(index, last),
    ); // past the end: that page has gone
    _jumping = false;
  }

  void _onMedia() {
    if (!mounted) return;
    _playback.update(session.media.value?.state ?? 'stopped');
    _refreshMedia();
  }

  /// Shows or hides Now playing as the session comes and goes, staying on the
  /// same page (or going to [goTo]) though the ones after it move along.
  void _refreshMedia([String? goTo]) {
    if (!mounted) return;
    final active = _mediaActive;
    if (active == _mediaWas) {
      if (goTo != null) jumpTo(_shown.indexWhere((p) => p.id == goTo));
      return;
    }
    final old = _shownWith(_mediaWas), now = _shownWith(active);
    _mediaWas = active;
    int? moved(int i) {
      final to = i < old.length ? now.indexWhere((p) => p.id == old[i].id) : -1;
      return to < 0 ? null : to;
    }

    _switch.remap(moved);
    _mediaSwitch.remap(moved);
    var at = goTo == null ? -1 : now.indexWhere((p) => p.id == goTo);
    // On the page that just went away: the one before it.
    if (at < 0) at = moved(page.value) ?? math.max(0, math.min(page.value - 1, now.length - 1));
    _newPager(at);
  }

  /// A fresh pager for a new number of pages, starting on [at]: an old one
  /// doesn't notice a page added out of sight.
  void _newPager(int at) {
    final old = _controller;
    setState(() => _controller = PageController(initialPage: _raw(at)));
    page.value = at;
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  void _mediaStarted() {
    final at = _placeOf(PageKind.media);
    if (at < 0) return; // hidden
    _whenPagerHas(at, () {
      if (mounted && _playback.on) _goToMedia();
    });
  }

  /// Runs [then] once the pager can reach page [index]: a page that has just come
  /// back takes the pager a frame or two to learn of.
  void _whenPagerHas(int index, VoidCallback then, [int tries = 5]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final p = _controller.hasClients ? _controller.position : null;
      if (tries > 0 &&
          (p == null ||
              !p.hasContentDimensions ||
              p.maxScrollExtent + 1 < index * p.viewportDimension)) {
        _whenPagerHas(index, then, tries - 1);
      } else {
        then();
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _goToMedia() {
    if (_gamePid != null) {
      _mediaOwed = true;
      return;
    }
    if (_mediaSwitch.started(current: page.value, statsIndex: _placeOf(PageKind.media))
        case final to?)
      jumpTo(to);
  }

  /// Back to where the switch to media came from, unless you moved since.
  void _mediaStopped() {
    final to = _mediaSwitch.ended(current: page.value);
    final was = _shownWith(_mediaWas);
    _refreshMedia(to != null && to < was.length ? was[to].id : null);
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
      final stats = _placeOf(PageKind.stats); // -1: hidden, stay put
      jumpTo(_switch.started(current: under ?? page.value, statsIndex: stats) ?? stats);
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

  /// Stats only while the stats page is showing, a game is on, or the clock
  /// page shows its dashboard face.
  void _syncStats() {
    final shown = _shown, at = page.value;
    final dash =
        at < shown.length &&
        shown[at].kind == PageKind.clock &&
        session.store.clockFace.value == 'dash';
    final want =
        (at < shown.length && shown[at].kind == PageKind.stats) ||
        _gameOn ||
        dash;
    if (want == _subscribed) return;
    _subscribed = want;
    session.send(StatsSub(want));
  }

  void _onPage(int raw) {
    final i = raw % _n;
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
    final edited = await editPages(
      context,
      layout,
      appLabels: session.store.showAppLabels,
      onSettingChanged: () => session.store.save(),
      sync: session.sync,
    );
    if (edited == null || !mounted) return;
    setState(() => layout = edited..addMediaPage());
    _newPager(math.min(page.value, math.max(0, _shown.length - 1)));
    _save();
  }

  Widget _page(DeckPage p) => switch (p.kind) {
    PageKind.pinned => PinnedPage(
      key: ValueKey(p.id),
      session: widget.session,
      page: p,
      onChanged: (_) => _save(),
      editing: pinnedEditing,
    ),
    PageKind.windows => WindowsPage(
      key: ValueKey(p.id),
      session: widget.session,
    ),
    PageKind.stats => StatsPage(key: ValueKey(p.id), session: widget.session),
    PageKind.custom => CustomPage(
      key: ValueKey(p.id),
      session: widget.session,
      page: p,
      onChanged: (_) => _save(),
    ),
    PageKind.workflows => WorkflowsPage(
      key: ValueKey(p.id),
      session: widget.session,
      page: p,
      onChanged: (_) => _save(),
    ),
    PageKind.clock => ClockPage(key: ValueKey(p.id), session: widget.session),
    PageKind.system => SystemPage(key: ValueKey(p.id), session: widget.session),
    PageKind.media => MediaPage(key: ValueKey(p.id), session: widget.session),
    PageKind.aiLimits => AiLimitsPage(
      key: ValueKey(p.id),
      session: widget.session,
    ),
    PageKind.batteries => BatteriesPage(
      key: ValueKey(p.id),
      session: widget.session,
    ),
    PageKind.todo => TodoPage(key: ValueKey(p.id), session: widget.session),
    PageKind.claude => ClaudePage(key: ValueKey(p.id), session: widget.session),
    PageKind.github => GitHubPage(key: ValueKey(p.id), session: widget.session),
    PageKind.buds => BudsPage(key: ValueKey(p.id), session: widget.session),
    PageKind.server => ServerPage(key: ValueKey(p.id), session: widget.session),
    PageKind.keyboard => KeyboardPage(key: ValueKey(p.id), session: widget.session),
    PageKind.game => GamePage(key: ValueKey(p.id), session: widget.session),
  };

  /// Long press the title, then slide: the finger's place along the screen is the page, like a scrollbar
  /// that turns pages at once. Letting go leaves you there.
  final _scrubbing = ValueNotifier(false);
  int _scrubbed = -1;

  void _scrubTo(double x) {
    final w = MediaQuery.sizeOf(context).width;
    if (w <= 0 || !_controller.hasClients) return;
    final to = (x / w * _n).floor().clamp(0, _n - 1);
    if (to == _scrubbed) return;
    _scrubbed = to;
    buzz();
    _controller.jumpToPage(_rawNow - _rawNow % _n + to);
  }

  void _scrubStart(LongPressStartDetails d) {
    _scrubbing.value = true;
    _scrubbed = -1;
    buzz();
    _scrubTo(d.globalPosition.dx);
  }

  void _scrubEnd() => _scrubbing.value = false;

  /// The page wheel, from the title: the chosen page, as yours (the switches leave you there).
  Future<void> _openWheel(List<DeckPage> shown, int at) async {
    final to = await pickPage(context, shown, at, kindIcon);
    if (!mounted) return;
    if (to == editPagesChoice)
      return _editPages(); // the small icon in the dial's corner
    if (to != null && _controller.hasClients)
      _controller.jumpToPage(_rawNow - _rawNow % _n + to);
  }

  @override
  void dispose() {
    session.game.removeListener(_onGame);
    session.state.removeListener(_onState);
    session.media.removeListener(_onMedia);
    session.store.clockFace.removeListener(_syncStats);
    _keys.setMethodCallHandler(null);
    _playback.dispose();
    _controller.dispose();
    page.dispose();
    _scrubbing.dispose();
    pinnedEditing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: Stack(
        children: [
          _deck(t),
          // While scrubbing: a track of dots, one per page, the current one lit.
          Positioned(
            top: 56,
            left: 24,
            right: 24,
            child: IgnorePointer(
              child: ValueListenableBuilder(
                valueListenable: _scrubbing,
                builder: (context, on, _) => AnimatedOpacity(
                  opacity: on ? 1 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: ValueListenableBuilder(
                    valueListenable: page,
                    builder: (context, at, _) => Container(
                      key: const ValueKey('page-scrub'),
                      height: 28,
                      decoration: BoxDecoration(
                        color: const Color(0xE61A1B1E),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: C.line),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          for (var i = 0; i < _shown.length; i++)
                            AnimatedContainer(
                              duration: const Duration(milliseconds: 100),
                              width: i == at ? 18 : 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: i == at ? C.accent : C.muted,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _deck(TextTheme t) {
    // One slim bar on top (page icons · title · buttons), so the tiles get the height.
    // The clock has the whole screen: its bar slides away there, and stays away.
    return Column(
      children: [
        ListenableBuilder(
          listenable: page,
          builder: (context, bar) => ClipRect(
            child: AnimatedAlign(
              key: const ValueKey('deck-bar'),
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              heightFactor: _onClock ? 0 : 1,
              child: bar,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: ValueListenableBuilder(
              valueListenable: page,
              builder: (context, at, _) {
                final shown = _shown;
                final current = at < shown.length ? shown[at] : null;
                return Row(
                  children: [
                    const Spacer(),
                    // The title opens the page wheel: spin to a page and tap it.
                    Semantics(
                      button: true,
                      label: '${current?.title ?? ''}: choose a page',
                      excludeSemantics: true,
                      child: GestureDetector(
                        onLongPressStart: _scrubStart,
                        onLongPressMoveUpdate: (d) =>
                            _scrubTo(d.globalPosition.dx),
                        onLongPressEnd: (_) => _scrubEnd(),
                        onLongPressCancel: _scrubEnd,
                        child: InkWell(
                          key: const ValueKey('page-title'),
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => _openWheel(shown, at),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 8,
                              children: [
                                const SizedBox(
                                  width: 16,
                                ), // balances the chevron, so the title stays centred
                                Flexible(
                                  child: Text(
                                    current?.title ?? '',
                                    style: t.titleLarge,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const Icon(
                                  LucideIcons.chevronDown,
                                  size: 16,
                                  color: C.muted,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            spacing: 8,
                            children: [
                              if (current?.kind == PageKind.pinned)
                                ValueListenableBuilder(
                                  valueListenable: pinnedEditing,
                                  // no pencil: a long press on an app starts editing, and this tick
                                  // is only there while editing, to finish
                                  builder: (context, editing, _) => !editing
                                      ? const SizedBox.shrink()
                                      : IconButton(
                                          tooltip: 'Done editing',
                                          style: roundButton().copyWith(
                                            fixedSize:
                                                const WidgetStatePropertyAll(
                                                  Size.square(32),
                                                ),
                                            minimumSize:
                                                const WidgetStatePropertyAll(
                                                  Size.square(32),
                                                ),
                                          ),
                                          padding: EdgeInsets.zero,
                                          icon: const Icon(
                                            LucideIcons.check,
                                            size: 16,
                                            color: C.accent,
                                          ),
                                          onPressed: () {
                                            pinnedEditing.value = false;
                                          },
                                        ),
                                ),
                              IconButton(
                                tooltip: 'Refresh connection',
                                style: roundButton(),
                                icon: const Icon(
                                  LucideIcons.refreshCw,
                                  size: 20,
                                ),
                                onPressed: session.reconnectNow,
                              ),
                              IconButton(
                                tooltip: 'Trackpad',
                                style: roundButton(),
                                icon: const Icon(LucideIcons.mouse, size: 20),
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          TrackpadScreen(session: session),
                                    ),
                                  );
                                },
                              ),
                              ValueListenableBuilder(
                                valueListenable: session.store.stayBright,
                                builder: (context, locked, _) => IconButton(
                                  tooltip: locked
                                      ? 'Let the screen dim'
                                      : 'Keep the screen bright',
                                  style: roundButton(),
                                  icon: Icon(
                                    locked
                                        ? LucideIcons.lock
                                        : LucideIcons.lockOpen,
                                    size: 20,
                                    color: locked ? C.accent : C.text,
                                  ),
                                  onPressed: () {
                                    session.store.stayBright.value = !locked;
                                    session.store.save();
                                  },
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        Expanded(
          child: Builder(
            builder: (context) {
              final shown = _shown;
              return PageView.builder(
                key: ValueKey(_controller),
                controller: _controller,
                onPageChanged: _onPage,
                // no end: the pages come round again
                itemBuilder: (context, raw) => _page(shown[raw % shown.length]),
              );
            },
          ),
        ),
      ],
    );
  }
}
