import 'dart:async';

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../session.dart';
import '../weather.dart';
import 'city_picker.dart';

// StandBy's layout in blues only: a deeper one for the weekday, a light one
// for the month and the big figures, a muted one for the caption.
const _deep = Color(0xFF4C9BFF);
const _light = Color(0xFF8FDBFF);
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

/// The dock clock: the date on the left half, the time and the weather on the
/// right, on pure black. It repaints when the minute changes (or the weather
/// arrives) and not otherwise.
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
    const big = TextStyle(fontSize: 200, height: 1, fontWeight: FontWeight.w700, fontFeatures: tnum, color: _light);
    final words = Theme.of(context).textTheme.headlineLarge!.copyWith(fontWeight: FontWeight.w700);
    final place = widget.session.store.place;
    final weather = _weather;
    final clock = SizedBox(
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
    );

    return ColoredBox(
      color: C.bg,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(32, 8, 32, 24),
        child: Row(spacing: 32, children: [
          Expanded(
            child: Column(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
              Text.rich(
                TextSpan(text: weekday, style: const TextStyle(color: _deep), children: [
                  TextSpan(text: ' ${monthDay.split(' ').first}', style: const TextStyle(color: _light)),
                ]),
                style: words.copyWith(fontSize: 48),
              ),
              Flexible(child: SizedBox(width: double.infinity, child: FittedBox(child: Text('${_time.day}', style: big)))),
            ]),
          ),
          // The right half: the time, and under it the weather or, without
          // any, the laptop's name.
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 8,
              children: weather != null
                  ? [
                      Flexible(child: clock),
                      Flexible(
                        child: SizedBox(
                          width: double.infinity,
                          child: FittedBox(child: _WeatherBlock(place: place!, weather: weather, style: words, onTap: _pickCity)),
                        ),
                      ),
                    ]
                  : [
                      Flexible(child: clock),
                      ValueListenableBuilder(
                        valueListenable: widget.session.laptop,
                        builder: (context, laptop, _) => laptop == null
                            ? const SizedBox.shrink()
                            : Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
                                const Icon(LucideIcons.laptop, size: 24, color: _soft),
                                Flexible(child: Text(laptop, style: words.copyWith(fontSize: 24, color: _soft), maxLines: 1, overflow: TextOverflow.ellipsis)),
                              ]),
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
                    ],
            ),
          ),
        ]),
      ),
    );
  }
}

/// Place, temperature and tomorrow, as in StandBy. A tap changes the city.
class _WeatherBlock extends StatelessWidget {
  const _WeatherBlock({required this.place, required this.weather, required this.style, required this.onTap});
  final Place place;
  final Weather weather;
  final TextStyle style;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          buzz();
          onTap();
        },
        child: SizedBox(
          width: 400, // scaled as a whole to the room there is
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, spacing: 8, children: [
              Flexible(child: Text(place.name, style: style.copyWith(fontSize: 24, color: _deep), maxLines: 1, overflow: TextOverflow.ellipsis)),
              const Icon(LucideIcons.navigation, size: 16, color: _deep),
            ]),
            Text('${weather.temp.round()}°', style: style.copyWith(fontSize: 88, height: 1.1, color: _light, fontFeatures: tnum)),
            Text(weather.outlook, style: style.copyWith(fontSize: 20, color: _soft), textAlign: TextAlign.center, maxLines: 2),
          ]),
        ),
      );
}
