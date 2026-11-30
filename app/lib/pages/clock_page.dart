import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../session.dart';

// StandBy's layout in blues only: a deeper one for the weekday, a light one
// for the month and the big figures, a muted one for the caption.
const _deep = Color(0xFF4C9BFF);
const _light = Color(0xFF8FDBFF);
const _soft = Color(0xFF7FA7C9);

/// The dock clock: the date on the left half, the time on the right, on pure
/// black. It repaints when the minute changes and not otherwise.
class ClockPage extends StatefulWidget {
  const ClockPage({super.key, required this.session, this.now = DateTime.now});
  final Session session;
  final DateTime Function() now;

  @override
  State<ClockPage> createState() => _ClockPageState();
}

class _ClockPageState extends State<ClockPage> {
  late DateTime _time = widget.now();
  Timer? _timer;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Timers stand still while the phone sleeps: look again on the way back.
    _lifecycle = AppLifecycleListener(onResume: _tick);
    _arm(_time);
  }

  /// One timer, to the start of the next minute.
  void _arm(DateTime from) {
    _timer?.cancel();
    _timer = Timer(Duration(microseconds: Duration.microsecondsPerMinute - from.microsecondsSinceEpoch % Duration.microsecondsPerMinute), _tick);
  }

  void _tick() {
    final now = widget.now();
    if (now.minute != _time.minute || now.difference(_time).abs() >= const Duration(minutes: 1)) setState(() => _time = now);
    _arm(now);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = MaterialLocalizations.of(context);
    final h24 = MediaQuery.alwaysUse24HourFormatOf(context);
    final time = TimeOfDay.fromDateTime(_time);
    // "Tue, Dec 1" (the app is English only).
    final [weekday, monthDay] = l.formatMediumDate(_time).split(', ');
    const big = TextStyle(fontSize: 200, height: 1, fontWeight: FontWeight.w700, fontFeatures: tnum, color: _light);
    final words = Theme.of(context).textTheme.headlineLarge!.copyWith(fontWeight: FontWeight.w700);

    return ColoredBox(
      color: C.bg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
        child: Row(spacing: 32, children: [
          Expanded(
            child: Column(children: [
              Text.rich(
                TextSpan(text: weekday, style: const TextStyle(color: _deep), children: [
                  TextSpan(text: ' ${monthDay.split(' ').first}', style: const TextStyle(color: _light)),
                ]),
                style: words.copyWith(fontSize: 48),
              ),
              Expanded(child: SizedBox.expand(child: FittedBox(child: Text('${_time.day}', style: big)))),
            ]),
          ),
          // The right half: the time and its caption. A weather block can go
          // in this column, above or below them.
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, spacing: 16, children: [
              Flexible(
                child: SizedBox(
                  width: double.infinity,
                  child: FittedBox(
                    child: Text.rich(
                      TextSpan(text: '${l.formatHour(time, alwaysUse24HourFormat: h24)}:${l.formatMinute(time)}', children: [
                        if (!h24)
                          TextSpan(
                            text: ' ${time.period == DayPeriod.am ? l.anteMeridiemAbbreviation : l.postMeridiemAbbreviation}',
                            style: const TextStyle(fontSize: 64),
                          ),
                      ]),
                      style: big,
                    ),
                  ),
                ),
              ),
              ValueListenableBuilder(
                valueListenable: widget.session.laptop,
                builder: (context, laptop, _) => laptop == null
                    ? const SizedBox.shrink()
                    : Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
                        const Icon(LucideIcons.laptop, size: 24, color: _soft),
                        Flexible(child: Text(laptop, style: words.copyWith(fontSize: 24, color: _soft), maxLines: 1, overflow: TextOverflow.ellipsis)),
                      ]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
