import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'connect_screen.dart';
import 'link/tcp_link.dart';
import 'look/look.dart';
import 'session.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final docs = await getApplicationDocumentsDirectory();
  final store = await Store.load(File('${docs.path}/pocketdeck.json'));
  final view = WidgetsBinding.instance.platformDispatcher.views.first;
  store.device = view.physicalSize.shortestSide / view.devicePixelRatio >= 600 ? 'Tablet' : 'Phone';

  final session = Session(open: TcpLink.connect, store: store);
  // The screen stays on while connected, and nowhere else.
  session.state.addListener(() => WakelockPlus.toggle(enable: session.state.value == LinkState.connected));
  session.start();
  runApp(PocketDeck(session: session));
}

class PocketDeck extends StatelessWidget {
  const PocketDeck({super.key, required this.session});
  final Session session;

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
              builder: (context, state, _) => state == LinkState.connected ? _Connected(session: session) : ConnectScreen(session: session),
            ),
          ),
        ),
      );
}

/// Stands in for the deck until the pages exist.
class _Connected extends StatelessWidget {
  const _Connected({required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => Center(
        child: ValueListenableBuilder(
          valueListenable: session.laptop,
          builder: (context, laptop, _) => Text('Connected to $laptop', style: Theme.of(context).textTheme.titleLarge),
        ),
      );
}
