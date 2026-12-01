import 'package:flutter/material.dart';

import '../protocol/msg.dart';
import '../session.dart';

/// Tells the laptop to send [kind]'s data while [child] is on screen: off when
/// the page is swiped away or the app is in the background, and asked again
/// after a reconnect.
class WidgetWatch extends StatefulWidget {
  const WidgetWatch({super.key, required this.session, required this.kind, required this.child});
  final Session session;
  final String kind; // ai, batteries, todo, claude or github
  final Widget child;

  @override
  State<WidgetWatch> createState() => _WidgetWatchState();
}

class _WidgetWatchState extends State<WidgetWatch> {
  late final AppLifecycleListener _lifecycle;
  var _showing = false;

  Session get session => widget.session;

  void _show(bool on) {
    if (on == _showing) return;
    _showing = on;
    final count = session.widgets.showing;
    final before = count[widget.kind] ?? 0;
    final after = count[widget.kind] = before + (on ? 1 : -1);
    // Two pages of a kind are both on screen mid-swipe: only the first and last say anything.
    if ((before == 0) != (after == 0)) session.send(WidgetSub(widget.kind, on));
  }

  void _onState() {
    if (_showing && session.state.value == LinkState.connected) session.send(WidgetSub(widget.kind, true));
  }

  @override
  void initState() {
    super.initState();
    session.state.addListener(_onState);
    _lifecycle = AppLifecycleListener(onHide: () => _show(false), onShow: () => _show(true));
    _show(true);
  }

  @override
  void dispose() {
    session.state.removeListener(_onState);
    _lifecycle.dispose();
    _show(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
