import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'connect_screen.dart';
import 'hid.dart';
import 'layout.dart';
import 'link/bt_link.dart';
import 'link/open_link.dart';
import 'link/tcp_link.dart';
import 'link/usb_listen.dart';
import 'link/wifi_link.dart';
import 'look/burn_in.dart';
import 'look/look.dart';
import 'pages/clock_page.dart';
import 'pages/deck_view.dart';
import 'session.dart';
import 'update_ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The whole screen is the deck, on its side; bars come back with a swipe.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  final docs = await getApplicationDocumentsDirectory();
  final store = await Store.load(File('${docs.path}/pocketdesk.json'));
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  final big = view.physicalSize.shortestSide / view.devicePixelRatio >= 600;
  store.device = Platform.isIOS ? (big ? 'iPad' : 'iPhone') : (big ? 'Tablet' : 'Phone');

  // On an iPhone the computer connects in over the cable; Android connects out through adb.
  final usb = Platform.isIOS ? UsbListen().accept : TcpLink.connect;
  final session = Session(
    open: () => openLink(store, usb: usb, wifi: WifiLink.connect, bluetooth: BtLink.connect),
    abort: Platform.isAndroid ? () => PlatformBtChannel().close().ignore() : null,
    store: store,
  );
  // While the app is on screen the device doesn't sleep or lock itself.
  unawaited(WakelockPlus.enable());
  session.start();
  runApp(PocketDesk(session: session));
}

class PocketDesk extends StatefulWidget {
  const PocketDesk({super.key, required this.session});
  final Session session;

  @override
  State<PocketDesk> createState() => PocketDeskState();
}

class PocketDeskState extends State<PocketDesk> {
  /// The deck keeps its place (and the game switch reaches it) across reconnects.
  var deck = GlobalKey<DeckViewState>();
  final navigator = GlobalKey<NavigatorState>();
  Session get session => widget.session;

  /// The screen must stay as it is: a game is on, it's locked bright, or the
  /// full screen lyrics are following a song.
  final keepBright = ValueNotifier(false);

  void _onKeepBright() => keepBright.value = session.game.value?.state == 'started' ||
      session.store.stayBright.value ||
      session.typingOnPhone.value ||
      (session.lyricsOnScreen.value && session.media.value?.state == 'playing');

  List<Listenable> get _brightReasons => [session.game, session.store.stayBright, session.lyricsOnScreen, session.media, session.typingOnPhone];

  @override
  void initState() {
    super.initState();
    for (final reason in _brightReasons) {
      reason.addListener(_onKeepBright);
    }
    _onKeepBright();
    session.store.applied.addListener(_settingsArrived);
    // a few seconds after start, look for a newer release (silent unless there is one)
    Future<void>.delayed(const Duration(seconds: 5), () {
      final context = navigator.currentContext;
      if (mounted && context != null) checkForUpdates(context, store: session.store, quiet: true);
    });
  }

  /// Settings from the account replaced the layout: build the deck again with it.
  void _settingsArrived() => setState(() => deck = GlobalKey<DeckViewState>());

  @override
  void dispose() {
    for (final reason in _brightReasons) {
      reason.removeListener(_onKeepBright);
    }
    session.store.applied.removeListener(_settingsArrived);
    keepBright.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        navigatorKey: navigator,
        title: 'PocketDesk',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          fontFamily: 'Rubik',
          scaffoldBackgroundColor: C.bg,
          colorScheme: const ColorScheme.dark(primary: C.accent, onPrimary: C.onAccent, surface: C.surface, error: C.error),
        ),
        // Over every screen (deck, trackpad, editors): the OLED is guarded, and
        // left alone it becomes a dimmed clock.
        builder: (context, child) => PressBuzz(
          child: BurnInGuard(
            keepBright: keepBright,
            // In the same safe area as the deck's clock page, so waking it doesn't shift it.
            idleScreen: Material(type: MaterialType.transparency, child: SafeArea(child: ClockPage(session: session))),
            child: child!,
          ),
        ),
        home: Scaffold(
          body: DotGround(
            child: ValueListenableBuilder(
              valueListenable: session.state,
              builder: (context, state, _) => switch (state) {
                LinkState.connected || LinkState.reconnecting => Stack(children: [
                    AbsorbPointer(
                      absorbing: state == LinkState.reconnecting,
                      child: AnimatedOpacity(
                        opacity: state == LinkState.reconnecting ? 0.4 : 1,
                        duration: const Duration(milliseconds: 200),
                        child: DeckView(key: deck, session: session, layout: session.store.layout ?? Layout.initial()),
                      ),
                    ),
                    // Not over a phone that is typing by Bluetooth: at the sign-in screen Desk isn't running yet.
                    if (state == LinkState.reconnecting)
                      ValueListenableBuilder(
                        valueListenable: HidKeyboard.instance.host,
                        builder: (context, host, _) => host == null ? _Reconnecting(onRefresh: session.reconnectNow) : const SizedBox.shrink(),
                      ),
                  ]),
                _ => ConnectScreen(session: session),
              },
            ),
          ),
        ),
      );
}

/// Over the deck while the link is down: the pages stay, dimmed.
class _Reconnecting extends StatelessWidget {
  const _Reconnecting({required this.onRefresh});
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Glass(
              radius: 24,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  spacing: 16,
                  children: [
                    Text('Reconnecting…', style: Theme.of(context).textTheme.titleMedium),
                    TextButton.icon(onPressed: onRefresh, icon: const Icon(LucideIcons.refreshCw, size: 16), label: const Text('Refresh')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
