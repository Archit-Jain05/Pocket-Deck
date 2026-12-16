import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../look/look.dart';
import '../session.dart' show Store;
import '../update.dart';
import '../update_ui.dart';

const privacyUrl = 'https://github.com/Archit-Jain05/Pocket-Desk/blob/main/PRIVACY.md';
const sourceUrl = 'https://github.com/Archit-Jain05/Pocket-Desk';

/// What the app keeps and sends, in plain words, with the full policy a tap away.
class AboutPage extends StatelessWidget {
  const AboutPage({super.key, this.open = _open, this.platform = const UpdatePlatform(), this.store});

  /// Opens a link outside the app.
  final Future<void> Function(String url) open;

  /// Where this build's version and update ability come from (a fake in tests).
  final UpdatePlatform platform;

  /// Where a turned-down update is remembered, so the start-up check stays quiet about it.
  final Store? store;

  static Future<void> _open(String url) => launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget point(String title, String body) => ListTile(title: Text(title), subtitle: Text(body, style: const TextStyle(color: C.muted)));
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(backgroundColor: C.bg, title: const Text('Privacy and about')),
      body: ListView(padding: const EdgeInsets.only(bottom: 32), children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Text('PocketDesk has no ads or analytics. Nothing leaves your phone except to your own laptop, unless you make the optional account.', style: t.titleMedium),
        ),
        point('Your laptop', 'Buttons, keys and what the pages show go only between this phone and the laptop you paired, over USB, Bluetooth or Wi-Fi.'),
        point('Kept on this phone', 'The pairing token, your layout and settings, and (in secure storage) a Server page key. Android backup is off. Clear the app’s data to remove it all.'),
        point('Weather and lyrics', 'Only when you use them: Open-Meteo gets the city you search for, and lrclib.net gets the song’s title, artist and length.'),
        point('Optional account', 'Only if you make one: your email, a leaderboard name, your settings and your Cat Hop best are kept on the PocketDesk server run by the developer. You can delete the account in the app. Without it nothing is sent.'),
        point('Permissions', 'Bluetooth, to reach your paired laptop; internet, for the lookups above and the local link; vibration, for button feedback. The GitHub download of the app also asks to install apps, only to install its own updates; it checks github.com for them.'),
        // only the GitHub build can install its own updates; the Play build updates through Play
        FutureBuilder(
          future: platform.info(),
          builder: (context, snap) => snap.data?.canInstall != true
              ? const SizedBox.shrink()
              : ListTile(
                  leading: const Icon(LucideIcons.download),
                  title: const Text('Check for updates'),
                  subtitle: Text('Version ${snap.data!.version}', style: const TextStyle(color: C.muted)),
                  onTap: () => checkForUpdates(context, platform: platform, store: store),
                ),
        ),
        ListTile(leading: const Icon(LucideIcons.shieldCheck), title: const Text('Privacy policy'), trailing: const Icon(LucideIcons.externalLink, size: 16), onTap: () => open(privacyUrl)),
        ListTile(leading: const Icon(LucideIcons.code), title: const Text('Source and issues'), trailing: const Icon(LucideIcons.externalLink, size: 16), onTap: () => open(sourceUrl)),
        ListTile(
          leading: const Icon(LucideIcons.scrollText),
          title: const Text('Open source licences'),
          onTap: () => showLicensePage(context: context, applicationName: 'PocketDesk'),
        ),
      ]),
    );
  }
}
