import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'look/look.dart';
import 'session.dart';

/// Everything before the deck: looking for the laptop, pairing, reconnecting.
class ConnectScreen extends StatelessWidget {
  const ConnectScreen({super.key, required this.session});
  final Session session;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: ValueListenableBuilder(
                valueListenable: session.state,
                builder: (context, state, _) => switch (state) {
                  LinkState.pairing => _Pairing(session: session),
                  LinkState.reconnecting => ValueListenableBuilder(
                      valueListenable: session.laptop,
                      builder: (context, laptop, _) => _Message(
                        icon: LucideIcons.refreshCw,
                        title: 'Reconnecting…',
                        detail: laptop == null ? 'Your pages are kept.' : 'Looking for $laptop. Your pages are kept.',
                      ),
                    ),
                  _ => const _Message(
                      icon: LucideIcons.usb,
                      title: 'Plug the phone into the laptop',
                      detail: 'PocketDeck needs to be running on the laptop, with USB debugging on here.',
                    ),
                },
              ),
            ),
          ),
        ),
      );
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.title, required this.detail});
  final IconData icon;
  final String title, detail;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Icon(icon, size: 48, color: C.accent),
      const SizedBox(height: 24),
      Text(title, style: t.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(detail, style: t.bodyMedium!.copyWith(color: C.muted), textAlign: TextAlign.center),
    ]);
  }
}

class _Pairing extends StatefulWidget {
  const _Pairing({required this.session});
  final Session session;

  @override
  State<_Pairing> createState() => _PairingState();
}

class _PairingState extends State<_Pairing> {
  var code = '';

  void press(String k) {
    setState(() {
      if (k == '<') {
        if (code.isNotEmpty) code = code.substring(0, code.length - 1);
      } else if (code.length < 6) {
        code += k;
      }
    });
    if (code.length == 6) {
      widget.session.pair(code);
      setState(() => code = '');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text('Pair with the laptop', style: t.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text('On the laptop: tray icon → Pair a device', style: t.bodyMedium!.copyWith(color: C.muted), textAlign: TextAlign.center),
      const SizedBox(height: 24),
      Text(
        [for (var i = 0; i < 6; i++) i < code.length ? code[i] : '·'].join(' '),
        style: dots(t.displaySmall!),
        semanticsLabel: '${code.length} of 6 digits',
      ),
      const SizedBox(height: 8),
      ValueListenableBuilder(
        valueListenable: widget.session.pairFailed,
        builder: (context, failed, _) => Text(
          failed ? "That code didn't work. Check the laptop and try again." : ' ',
          style: t.bodyMedium!.copyWith(color: C.error),
          textAlign: TextAlign.center,
        ),
      ),
      const SizedBox(height: 24),
      KeyPad(onKey: press),
    ]);
  }
}
