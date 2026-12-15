import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../sync.dart';

/// Sign in to (or make) an account on a PocketDesk server. It's optional: it only
/// carries your settings from phone to phone and puts your Cat Hop best on a leaderboard.
class AccountPage extends StatefulWidget {
  const AccountPage({super.key, required this.sync});
  final Sync sync;

  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  Sync get sync => widget.sync;
  final server = TextEditingController(), email = TextEditingController(), name = TextEditingController(), password = TextEditingController(), invite = TextEditingController();
  var create = false, busy = false;
  String? problem;

  @override
  void initState() {
    super.initState();
    server.text = sync.store.syncUrl ?? '';
    email.text = sync.store.syncEmail ?? '';
    // typing a long address and password is easier with the phone upright
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    for (final c in [server, email, name, password, invite]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> run(Future<String?> Function() job) async {
    setState(() {
      busy = true;
      problem = null;
    });
    final failed = await job();
    if (!mounted) return;
    setState(() {
      busy = false;
      problem = failed;
      if (failed == null) password.clear();
    });
  }

  Future<void> confirmDelete() async {
    final word = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('This removes your account, your synced settings and your leaderboard score from the server. What\'s on this phone stays.'),
          const SizedBox(height: 8),
          TextField(controller: word, obscureText: true, decoration: const InputDecoration(labelText: 'Password')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete account')),
        ],
      ),
    );
    final typed = word.text;
    word.dispose();
    if (ok == true) await run(() => sync.deleteAccount(typed));
  }

  String _when(BuildContext context, DateTime d) {
    final loc = MaterialLocalizations.of(context);
    return '${loc.formatShortDate(d)}, ${loc.formatTimeOfDay(TimeOfDay.fromDateTime(d))}';
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget field(TextEditingController c, String label, {bool secret = false, TextInputType? type, String? hint}) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: TextField(controller: c, obscureText: secret, keyboardType: type, autocorrect: false, decoration: InputDecoration(labelText: label, hintText: hint)),
        );
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(backgroundColor: C.bg, title: const Text('Account and leaderboard')),
      body: ListenableBuilder(
        listenable: Listenable.merge([sync.account, sync.error, sync.lastSynced]),
        builder: (context, _) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          if (sync.signedIn) ...[
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(LucideIcons.cloud, color: C.accent),
              title: Text('Signed in as ${sync.store.syncName ?? sync.store.syncEmail}', style: t.titleMedium),
              subtitle: Text('${sync.store.syncEmail}\n${sync.store.syncUrl}', style: const TextStyle(color: C.muted)),
              isThreeLine: true,
            ),
            if (sync.error.value != null)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(sync.error.value!, style: TextStyle(color: Theme.of(context).colorScheme.error)))
            else if (sync.lastSynced.value != null)
              Padding(padding: const EdgeInsets.only(bottom: 8), child: Text('Synced ${_when(context, sync.lastSynced.value!)}', style: const TextStyle(color: C.muted))),
            const Text('Your layout, pages and settings follow this account to other phones, and your Cat Hop best is on the leaderboard.', style: TextStyle(color: C.muted)),
            const SizedBox(height: 16),
            FilledButton.icon(onPressed: busy
                  ? null
                  : () => run(() async {
                        await sync.syncNow();
                        return sync.error.value;
                      }), icon: const Icon(LucideIcons.refreshCw), label: const Text('Sync now')),
            const SizedBox(height: 8),
            TextButton(onPressed: busy ? null : () => sync.signOut(), child: const Text('Sign out')),
            TextButton(onPressed: busy ? null : confirmDelete, child: const Text('Delete account and synced data')),
          ] else ...[
            Text('Optional. PocketDesk works fully without an account. Sign in to your own PocketDesk server only if you want your settings to follow you across phones, or to join the Cat Hop leaderboard.', style: t.bodyMedium!.copyWith(color: C.muted)),
            const SizedBox(height: 16),
            SegmentedButton<bool>(
              segments: const [ButtonSegment(value: false, label: Text('Sign in')), ButtonSegment(value: true, label: Text('Create account'))],
              selected: {create},
              onSelectionChanged: (v) => setState(() => create = v.first),
            ),
            const SizedBox(height: 16),
            field(server, 'Server address', type: TextInputType.url, hint: 'https://…'),
            field(email, 'Email', type: TextInputType.emailAddress),
            if (create) field(name, 'Name on the leaderboard'),
            field(password, 'Password', secret: true),
            if (create) field(invite, 'Invite code (only if your server asks)'),
            if (problem != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(problem!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            FilledButton(
              onPressed: busy ? null : () => run(() => sync.signIn(server.text, email.text, password.text, create: create, name: name.text, invite: invite.text)),
              child: Text(busy ? 'One moment…' : create ? 'Create account' : 'Sign in'),
            ),
          ],
        ]),
      ),
    );
  }
}
