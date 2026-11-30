import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'connect_screen.dart';
import 'layout.dart';
import 'link/bt_link.dart';
import 'link/open_link.dart';
import 'link/tcp_link.dart';
import 'look/burn_in.dart';
import 'look/look.dart';
import 'pages/deck_view.dart';
import 'session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The whole screen is the deck, on its side; bars come back with a swipe.
  await SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  final docs = await getApplicationDocumentsDirectory();
  final store = await Store.load(File('${docs.path}/pocketdeck.json'));
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  store.device = view.physicalSize.shortestSide / view.devicePixelRatio >= 600 ? 'Tablet' : 'Phone';

  final session = Session(open: () => openLink(store, usb: TcpLink.connect, bluetooth: BtLink.connect), store: store);
  // The screen stays on while connected, and nowhere else.
  session.state.addListener(() => WakelockPlus.toggle(enable: session.state.value == LinkState.connected));
  session.start();
  runApp(PocketDeck(session: session));
}

class PocketDeck extends StatefulWidget {
  const PocketDeck({super.key, required this.session});
  final Session session;

  @override
  State<PocketDeck> createState() => PocketDeckState();
}

class PocketDeckState extends State<PocketDeck> {
  /// The deck keeps its place (and the game switch reaches it) across reconnects.
  final deck = GlobalKey<DeckViewState>();
  Session get session => widget.session;

  /// A game is on: the burn-in guard keeps the stats bright.
  final gameOn = ValueNotifier(false);

  void _onGame() => gameOn.value = session.game.value?.state == 'started';

  @override
  void initState() {
    super.initState();
    session.game.addListener(_onGame);
    _onGame();
  }

  @override
  void dispose() {
    session.game.removeListener(_onGame);
    gameOn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'PocketDeck',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          brightness: Brightness.dark,
          fontFamily: 'Rubik',
          scaffoldBackgroundColor: C.bg,
          colorScheme: const ColorScheme.dark(primary: C.accent, onPrimary: C.onAccent, surface: C.surface, error: C.error),
        ),
        home: Scaffold(
          body: DotGround(
            child: ValueListenableBuilder(
              valueListenable: session.state,
              builder: (context, state, _) => switch (state) {
                // The screen stays on while connected: guard the OLED against burn-in.
                LinkState.connected || LinkState.reconnecting => BurnInGuard(keepBright: gameOn, child: Stack(children: [
                    AbsorbPointer(
                      absorbing: state == LinkState.reconnecting,
                      child: AnimatedOpacity(
                        opacity: state == LinkState.reconnecting ? 0.4 : 1,
                        duration: const Duration(milliseconds: 200),
                        child: DeckView(key: deck, session: session, layout: session.store.layout ?? Layout.initial()),
                      ),
                    ),
                    if (state == LinkState.reconnecting) const _Reconnecting(),
                  ])),
                _ => ConnectScreen(session: session),
              },
            ),
          ),
        ),
      );
}

/// Over the deck while the link is down: the pages stay, dimmed.
class _Reconnecting extends StatelessWidget {
  const _Reconnecting();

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
                child: Text('Reconnecting…', style: Theme.of(context).textTheme.titleMedium),
              ),
            ),
          ),
        ),
      );
}
