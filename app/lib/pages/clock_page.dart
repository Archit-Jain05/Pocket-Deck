import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../session.dart';
import '../weather.dart';
import 'city_picker.dart';
import 'flip_card.dart';

// Blues only: a deeper one for the weekday and the city, a pale one for the
// figures on the cards, a muted one for the captions.
const _deep = Color(0xFF4C9BFF);
const _face = Color(0xFFDCEBFF);
const _soft = Color(0xFF7FA7C9);

/// The last answer for one city.
class _Sky {
  _Sky(this.place);
  final Place place;
  Weather? weather;
  DateTime? asked, got;
  var busy = false, failed = false;
}

/// Outlives the page, so swiping away and back doesn't ask again.
final _skies = Expando<_Sky>();

/// The dock clock, as a flip clock: the hours and minutes on two big
/// split-flap cards that turn over as the minute changes, and under them the
/// date on small cards with the weather (or the laptop's name) beside it, on
/// pure black. It repaints when the minute changes (or the weather arrives)
/// and not otherwise.
class ClockPage extends StatefulWidget {
  const ClockPage({super.key, required this.session, this.now = DateTime.now, this.fetch = httpFetch});
  final Session session;
  final DateTime Function() now;
  final Fetch fetch;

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
    _refresh(_time);
  }

  /// Asks for the weather when it's due: every 30 minutes, or 5 after a
  /// failure. Only from this page, and only while the app is in front.
  Future<void> _refresh(DateTime now) async {
    final store = widget.session.store;
    final place = store.place;
    final front = const [null, AppLifecycleState.resumed, AppLifecycleState.inactive].contains(WidgetsBinding.instance.lifecycleState);
    if (place == null || !front) return;
    var sky = _skies[store];
    if (sky == null || sky.place != place) sky = _skies[store] = _Sky(place);
    final wait = Duration(minutes: sky.failed ? 5 : 30);
    if (sky.busy || (sky.asked != null && now.difference(sky.asked!).abs() < wait)) return;
    sky
      ..busy = true
      ..asked = now;
    final weather = await fetchWeather(place, widget.fetch);
    sky
      ..busy = false
      ..failed = weather == null;
    if (weather == null) return;
    sky
      ..weather = weather
      ..got = now;
    if (mounted) setState(() {});
  }

  /// The weather to show: this city's, and under an hour old.
  Weather? get _weather {
    final sky = _skies[widget.session.store];
    if (sky == null || sky.place != widget.session.store.place || sky.got == null) return null;
    return _time.difference(sky.got!) < const Duration(hours: 1) ? sky.weather : null;
  }

  Future<void> _pickCity() async {
    final store = widget.session.store;
    final picked = await Navigator.of(context).push<({Place? place})>(
      MaterialPageRoute(fullscreenDialog: true, builder: (_) => CityPicker(fetch: widget.fetch, canTurnOff: store.place != null)),
    );
    if (picked == null) return;
    // Saved even if the deck has moved on meanwhile (a game started).
    store.place = picked.place;
    store.save();
    if (!mounted) return;
    setState(() {});
    _refresh(widget.now());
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
    _refresh(now);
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
    final hour = l.formatHour(time, alwaysUse24HourFormat: h24), minute = l.formatMinute(time);
    final period = h24 ? null : (time.period == DayPeriod.am ? l.anteMeridiemAbbreviation : l.postMeridiemAbbreviation);
    final words = Theme.of(context).textTheme.headlineLarge!.copyWith(fontWeight: FontWeight.w700);
    final digits = words.copyWith(fontSize: 200, height: 1, fontFeatures: tnum);
    final place = widget.session.store.place;
    final weather = _weather;

    return ColoredBox(
      color: C.bg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
        child: LayoutBuilder(builder: (context, box) {
          // the date and weather underneath, leaving the weather at least half the width
          final row = math.min((box.maxHeight * 0.2).clamp(48.0, 120.0), box.maxWidth * 0.1);
          final gap = (box.maxHeight * 0.05).clamp(12.0, 32.0);
          final cardH = box.maxHeight - row - gap;
          final cardW = math.min((box.maxWidth - gap) / 2, cardH * 1.2);
          Widget card(String text, double width, {String? label, Color colour = _face, double height = 0}) => SizedBox(
                width: width,
                height: height == 0 ? row : height,
                child: FlipCard(text, label: label, style: digits.copyWith(color: colour), labelStyle: words.copyWith(color: _soft)),
              );
          return Column(spacing: gap, children: [
            Expanded(
              child: Semantics(
                label: period == null ? '$hour:$minute' : '$hour:$minute $period',
                excludeSemantics: true,
                child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: gap, children: [
                  card(hour, cardW, label: period, height: cardH),
                  card(minute, cardW, height: cardH),
                ]),
              ),
            ),
            SizedBox(
              height: row,
              child: Row(spacing: gap, children: [
                // TUE  1  DEC, each on its own card
                card(weekday.toUpperCase(), row * 1.5, colour: _deep),
                card('${_time.day}', row * 1.15),
                card(monthDay.split(' ').first.toUpperCase(), row * 1.5),
                Expanded(
                  child: weather != null
                      ? GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: _pickCity,
                          child: Row(mainAxisAlignment: MainAxisAlignment.end, spacing: gap * 0.75, children: [
                            Flexible(
                              child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                                Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
                                  Flexible(child: Text(place!.name, style: words.copyWith(fontSize: row * 0.3, color: _deep), maxLines: 1, overflow: TextOverflow.ellipsis)),
                                  Icon(LucideIcons.navigation, size: row * 0.2, color: _deep),
                                ]),
                                Text(weather.outlook, style: words.copyWith(fontSize: row * 0.2, color: _soft), textAlign: TextAlign.end, maxLines: 2, overflow: TextOverflow.ellipsis),
                              ]),
                            ),
                            card('${weather.temp.round()}°', row * 1.4),
                          ]),
                        )
                      : Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 8, children: [
                          Flexible(
                            child: ValueListenableBuilder(
                              valueListenable: widget.session.laptop,
                              builder: (context, laptop, _) => laptop == null
                                  ? const SizedBox.shrink()
                                  : Row(mainAxisAlignment: MainAxisAlignment.end, spacing: 8, children: [
                                      const Icon(LucideIcons.laptop, size: 20, color: _soft),
                                      Flexible(child: Text(laptop, style: words.copyWith(fontSize: 20, color: _soft), maxLines: 1, overflow: TextOverflow.ellipsis)),
                                    ]),
                            ),
                          ),
                          if (place == null)
                            TextButton.icon(
                              style: TextButton.styleFrom(foregroundColor: _soft),
                              onPressed: _pickCity,
                              icon: const Icon(LucideIcons.mapPin, size: 16, color: _soft),
                              label: const Text('Set city'),
                            )
                          else
                            IconButton(tooltip: 'Change city', style: roundButton(), onPressed: _pickCity, icon: const Icon(LucideIcons.mapPin, size: 16, color: _soft)),
                        ]),
                ),
              ]),
            ),
          ]);
        }),
      ),
    );
  }
}
