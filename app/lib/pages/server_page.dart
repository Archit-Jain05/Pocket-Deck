import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../look/look.dart';
import '../server/server_client.dart';
import '../session.dart';

/// The home server (a Raspberry Pi) at a glance, read straight from its dashboard's
/// /api/widget over the internet or Tailscale: the phone asks, not the laptop. The
/// address and a read-only widget key are typed in once (the key is kept in secure
/// storage). Pull down, or wait half a minute, to refresh.
class ServerPage extends StatefulWidget {
  const ServerPage({
    super.key,
    required this.session,
    this.keys = const SecureKeyStore(),
    this.fetch = fetchServer,
    this.open = _open,
    this.every = const Duration(seconds: 30),
  });
  final Session session;
  final KeyStore keys;
  final ServerFetch fetch;
  final Future<void> Function(String url) open;
  final Duration every;

  static Future<void> _open(String url) =>
      launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);

  @override
  State<ServerPage> createState() => _ServerPageState();
}

class _ServerPageState extends State<ServerPage> {
  ServerResult? _result; // null: nothing yet
  String? _key;
  var _keyRead = false;
  Timer? _timer;
  var _asking = false;

  String? get _address => widget.session.store.serverAddress;
  bool get _configured =>
      (_address?.trim().isNotEmpty ?? false) && (_key?.isNotEmpty ?? false);

  @override
  void initState() {
    super.initState();
    _start();
  }

  Future<void> _start() async {
    _key = await widget.keys.read();
    _keyRead = true;
    if (!mounted) return;
    setState(() {});
    await _refresh();
    _timer = Timer.periodic(widget.every, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (!_configured || _asking) return;
    final r = await widget.fetch(_address!, _key!);
    if (mounted) setState(() => _result = r);
  }

  Future<void> _setup() async {
    _asking = true;
    final address = TextEditingController(text: _address ?? '');
    final key = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Home server'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                key: const ValueKey('server-address'),
                controller: address,
                keyboardType: TextInputType.url,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Dashboard address',
                ),
              ),
              TextField(
                key: const ValueKey('server-key'),
                controller: key,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Widget key',
                  helperText: (_key?.isNotEmpty ?? false)
                      ? 'Leave empty to keep the key you have'
                      : 'Paste it from the dashboard’s Widgets page',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    _asking = false;
    if (saved != true || !mounted) return;
    final store = widget.session.store;
    store.serverAddress = address.text.trim().isEmpty
        ? null
        : address.text.trim();
    unawaited(store.save());
    if (key.text.trim().isNotEmpty) {
      _key = key.text.trim();
      await widget.keys.write(_key!);
    }
    setState(() => _result = null);
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    if (!_keyRead) return const SizedBox();
    final t = Theme.of(context).textTheme;
    final r = _result;
    if (!_configured || r is ServerNeedsKey) {
      return _Message(
        icon: LucideIcons.keyRound,
        title: 'Add a widget key',
        note: _configured
            ? 'The dashboard turned the key down. Make a new one on its Widgets page.'
            : 'Type the dashboard’s address and paste a widget key from its Widgets page.',
        action: 'Set up',
        onAction: _setup,
      );
    }
    if (r is ServerDown) {
      return _Message(
        icon: LucideIcons.serverOff,
        title: 'Server down',
        note: 'No answer from the dashboard.',
        action: 'Try again',
        onAction: _refresh,
        onSettings: _setup,
      );
    }
    if (r is! ServerOk)
      return Center(
        child: Text(
          'Asking the server…',
          style: t.bodyLarge!.copyWith(color: C.muted),
        ),
      );
    final s = r.status;
    return RefreshIndicator(
      onRefresh: _refresh,
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight - 24),
            child: _Status(
              s,
              onOpen: () => widget.open(normaliseAddress(_address!)),
              onSettings: _setup,
            ),
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.note,
    required this.action,
    required this.onAction,
    this.onSettings,
  });
  final IconData icon;
  final String title, note, action;
  final VoidCallback onAction;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 40, color: C.accent),
          const SizedBox(height: 8),
          Text(title, style: t.headlineSmall),
          const SizedBox(height: 8),
          Text(
            note,
            style: t.bodyMedium!.copyWith(color: C.muted),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              FilledButton(onPressed: onAction, child: Text(action)),
              if (onSettings != null)
                OutlinedButton(
                  onPressed: onSettings,
                  child: const Text('Settings'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// A figure with a name over it and a line under it, on glass.
class _Stat extends StatelessWidget {
  const _Stat(this.name, this.value, this.note, {this.colour = C.text});
  final String name, value, note;
  final Color colour;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Glass(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(name, style: t.bodySmall!.copyWith(color: C.muted)),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: t.headlineMedium!.copyWith(
                  color: colour,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              note,
              style: t.bodySmall!.copyWith(color: C.muted),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot(this.colour, {this.size = 10});
  final Color colour;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
  );
}

class _Status extends StatelessWidget {
  const _Status(this.s, {required this.onOpen, required this.onSettings});
  final ServerStatus s;
  final VoidCallback onOpen, onSettings;

  String _num(num v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final state = !s.ok ? C.error : (s.attention > 0 ? C.watch : C.good);
    final hot = s.tempC == null
        ? C.text
        : (s.tempC! >= 80 ? C.error : (s.tempC! >= 70 ? C.watch : C.text));
    final tight = s.usedPct >= 90
        ? C.error
        : (s.usedPct >= 80 ? C.watch : C.text);
    final full = s.diskUsedPct >= 90
        ? C.error
        : (s.diskUsedPct >= 80 ? C.watch : C.text);
    final attentionAlerts = s.alerts.where((a) => a.needsAttention).toList();
    final otherAlerts = s.alerts.where((a) => !a.needsAttention).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            _Dot(state, size: 14),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                s.status,
                style: t.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (s.uptime.isNotEmpty)
              Text(
                'up ${s.uptime}',
                style: t.bodyMedium!.copyWith(color: C.muted),
              ),
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Server settings',
              onPressed: onSettings,
              icon: const Icon(LucideIcons.settings, size: 20, color: C.muted),
              style: roundButton(),
            ),
          ],
        ),
        const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 8,
            children: [
              Expanded(
                flex: 5,
                child: Column(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: _Stat(
                              'Memory',
                              '${_num(s.usedPct)}%',
                              '${_num(s.freeMb)} of ${_num(s.totalMb)} MB free',
                              colour: tight,
                            ),
                          ),
                          Expanded(
                            child: _Stat(
                              'Temperature',
                              s.tempC == null ? '—' : '${_num(s.tempC!)}°C',
                              s.sessions > 0
                                  ? '${s.sessions} Claude session${s.sessions == 1 ? '' : 's'} running'
                                  : 'No sessions running',
                              colour: hot,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Row(
                        spacing: 8,
                        children: [
                          Expanded(
                            child: _Stat(
                              'Storage',
                              '${_num(s.diskUsedPct)}%',
                              s.diskErrors > 0
                                  ? '${s.diskErrors} disk error${s.diskErrors == 1 ? '' : 's'}'
                                  : 'No disk errors',
                              colour: s.diskErrors > 0 ? C.error : full,
                            ),
                          ),
                          Expanded(
                            child: _Stat(
                              'Last backup',
                              s.backupAgo.isEmpty ? '—' : s.backupAgo,
                              s.backupOk
                                  ? 'Backed up fine'
                                  : 'The backup failed',
                              colour: s.backupOk ? C.text : C.error,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                flex: 4,
                child: Glass(
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Apps · ${s.appsUp} of ${s.appsTotal} running',
                          style: t.bodySmall!.copyWith(color: C.muted),
                        ),
                        const SizedBox(height: 8),
                        for (final a in s.apps)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Row(
                              children: [
                                _Dot(
                                  a.state == 'running' ? C.good : C.error,
                                  size: 8,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    a.name,
                                    style: t.bodyMedium,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                if (a.state != 'running')
                                  Text(
                                    a.state,
                                    style: t.bodySmall!.copyWith(
                                      color: C.error,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        if (s.alerts.isNotEmpty) ...[
                          const Divider(height: 16, color: C.line),
                          Text(
                            'Latest alerts',
                            style: t.bodySmall!.copyWith(color: C.muted),
                          ),
                          const SizedBox(height: 8),
                          for (final a in [
                            ...attentionAlerts,
                            ...otherAlerts,
                          ].take(4))
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    a.needsAttention
                                        ? LucideIcons.triangleAlert
                                        : LucideIcons.check,
                                    size: 14,
                                    color: a.needsAttention ? C.watch : C.muted,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      a.when.isEmpty
                                          ? a.text
                                          : '${a.text} · ${a.when}',
                                      style: t.bodySmall,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerRight,
          child: OutlinedButton.icon(
            onPressed: onOpen,
            icon: const Icon(LucideIcons.externalLink, size: 16),
            label: const Text('Open dashboard'),
          ),
        ),
      ],
    );
  }
}
