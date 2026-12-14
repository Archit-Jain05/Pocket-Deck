import 'dart:io';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'look/look.dart';
import 'link/bt_link.dart';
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
              // Wide enough in landscape for the pairing pad's two columns.
              constraints: BoxConstraints(maxWidth: MediaQuery.orientationOf(context) == Orientation.landscape ? 760 : 400),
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
                  // An iPhone finds the Mac on Wi-Fi and Bluetooth by itself, once the cable has introduced them.
                  _ when Platform.isIOS => const _Message(
                      icon: LucideIcons.usb,
                      title: 'Plug the iPhone into the computer',
                      detail: 'PocketDeck needs to be running there. After the first time, Wi-Fi or Bluetooth reach it too.',
                    ),
                  _ => Column(mainAxisSize: MainAxisSize.min, children: [
                      ListenableBuilder(
                        listenable: Listenable.merge([session.problem, session.picked]),
                        builder: (context, _) => session.store.btName == null
                            ? const _Message(
                                icon: LucideIcons.usb,
                                title: 'Connect the phone to the laptop',
                                detail: 'Plug it in, or turn on Wireless debugging here. PocketDeck needs to be running on the laptop.',
                              )
                            : _Message(
                                icon: LucideIcons.bluetooth,
                                title: 'Looking for ${session.store.btName} over Bluetooth…',
                                detail: [
                                  'Plugging in or Wireless debugging works too. PocketDeck needs to be running on the laptop, and the laptop paired in Bluetooth settings.',
                                  if (session.problem.value != null) 'Last try: ${session.problem.value}',
                                ].join('\n'),
                              ),
                      ),
                      const SizedBox(height: 24),
                      FilledButton.icon(onPressed: session.reconnectNow, icon: const Icon(LucideIcons.refreshCw), label: const Text('Refresh connection')),
                      const SizedBox(height: 8),
                      _BluetoothChoice(session: session),
                    ]),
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
    final info = <Widget>[
      Text(Platform.isIOS ? 'Pair with the computer' : 'Pair with the laptop', style: t.titleLarge, textAlign: TextAlign.center),
      const SizedBox(height: 8),
      Text(
        Platform.isIOS ? 'On the Mac: PocketDeck in the menu bar → Pair a device' : 'On the laptop: tray icon → Pair a device',
        style: t.bodyMedium!.copyWith(color: C.muted),
        textAlign: TextAlign.center,
      ),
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
    ];
    // On its side, the phone is too short for a column: the code and messages beside the keypad.
    if (MediaQuery.orientationOf(context) == Orientation.landscape) {
      return Row(crossAxisAlignment: CrossAxisAlignment.center, spacing: 32, children: [
        Expanded(child: Column(mainAxisSize: MainAxisSize.min, children: info)),
        SizedBox(width: 320, child: KeyPad(onKey: press)),
      ]);
    }
    return Column(mainAxisSize: MainAxisSize.min, children: [...info, const SizedBox(height: 24), KeyPad(onKey: press)]);
  }
}

/// No cable: fall back to a laptop paired in Android's Bluetooth settings.
class _BluetoothChoice extends StatefulWidget {
  const _BluetoothChoice({required this.session});
  final Session session;

  @override
  State<_BluetoothChoice> createState() => _BluetoothChoiceState();
}

class _BluetoothChoiceState extends State<_BluetoothChoice> {
  Store get store => widget.session.store;

  void say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> choose() async {
    if (!await PlatformBtChannel.ensurePermission()) return say('PocketDeck needs the Nearby devices permission for Bluetooth.');
    final devices = await PlatformBtChannel().bonded();
    if (!mounted) return;
    if (devices.isEmpty) return say("Pair the laptop in Android's Bluetooth settings first.");
    final picked = await showModalBottomSheet<(String, String)?>(
      context: context,
      backgroundColor: C.surface,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          for (final d in devices) ListTile(leading: const Icon(LucideIcons.bluetooth), title: Text(d.$1), subtitle: Text(d.$2), onTap: () => Navigator.pop(context, d)),
          ListTile(leading: const Icon(LucideIcons.usb), title: const Text('USB only'), onTap: () => Navigator.pop(context, ('', ''))),
        ]),
      ),
    );
    if (picked == null) return;
    setState(() {
      store.btName = picked.$1.isEmpty ? null : picked.$1;
      store.btAddress = picked.$2.isEmpty ? null : picked.$2;
    });
    await store.save();
    widget.session.picked.value++;
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
        onPressed: choose,
        icon: const Icon(LucideIcons.bluetooth),
        label: Text(store.btName == null ? 'No cable? Use Bluetooth' : 'Bluetooth: ${store.btName} · Change'),
      );
}
