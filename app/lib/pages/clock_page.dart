import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../session.dart';
import '../weather.dart';
import '../protocol/msg.dart';
import 'city_picker.dart';
import 'clock_faces.dart';
import 'colour_slider.dart';
import 'clock_look.dart';
import 'flip_card.dart';
import 'system_page.dart' show SystemWatch;
import 'widget_watch.dart';

// Blues only: a deeper one for the weekday and the city, a pale one for the
// figures on the cards, a muted one for the captions.
const _deep = Color(0xFF4C9BFF);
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

/// The dock clock, on pure black, in one of nine faces (see clock_look.dart):
/// the flip clock, StandBy's digital, glow, night, analog and weather faces,
/// and a dashboard of the laptop. A long press buzzes and shrinks the clock
/// into the editor: swipe sideways through the faces, up and down through the
/// shown face's settings (colour, 12- or 24-hour, tiles), and tap to keep it.
/// It repaints when the minute changes (each second for a second hand) and
/// not otherwise.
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
  PageController? _editing; // the faces, side by side, while the editor is open
  var _layer = 0; // 0: the face itself; then its settings, one per swipe up

  Store get _store => widget.session.store;
  String get _current => faces.containsKey(_store.clockFace.value) ? _store.clockFace.value : 'flip';
  ClockLook _look(String face) => ClockLook.of(face, _store.clockLooks[face]);
  bool get _seconds => _current == 'analog' || _current == 'dial' || _editing != null;

  List<String> _layers(String face) => ['face', 'colour', if (faces[face]!.time) 'hours', if (faces[face]!.tiles) 'tiles'];

  String get _shown {
    final c = _editing;
    if (c == null) return _current;
    final i = c.hasClients && c.position.hasContentDimensions ? (c.page ?? 0).round() : faces.keys.toList().indexOf(_current);
    return faces.keys.elementAt(i.clamp(0, faces.length - 1));
  }

  void _openEditor() {
    buzz();
    HapticFeedback.heavyImpact();
    setState(() {
      _layer = 0;
      _custom = false;
      _editing = PageController(initialPage: faces.keys.toList().indexOf(_current), viewportFraction: 0.8);
    });
    _arm(widget.now());
  }

  /// Keeps the face being shown, and leaves the editor.
  void _closeEditor() {
    buzz();
    _store.clockFace.value = _shown;
    _store.save();
    final c = _editing;
    setState(() => _editing = null);
    WidgetsBinding.instance.addPostFrameCallback((_) => c?.dispose());
    _tick();
  }

  void _setLook(String face, ClockLook look, {bool save = true}) {
    setState(() => _store.clockLooks[face] = look.toJson());
    if (save) _store.save();
  }

  // The custom colour sliders (instead of the swatches), and the colour they are making.
  var _custom = false;
  var _hsv = const HSVColor.fromAHSV(1, 210, 0.6, 1);

  void _swipeLayer(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0, layers = _layers(_shown).length;
    final to = v < -150 ? _layer + 1 : (v > 150 ? _layer - 1 : _layer);
    if (to == _layer || to < 0 || to >= layers) return;
    buzz();
    setState(() {
      _layer = to;
      _custom = false;
    });
  }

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
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => CityPicker(fetch: widget.fetch, canTurnOff: store.place != null),
      ),
    );
    if (picked == null) return;
    // Saved even if the deck has moved on meanwhile (a game started).
    store.place = picked.place;
    store.save();
    if (!mounted) return;
    setState(() {});
    _refresh(widget.now());
  }

  /// One timer, to the start of the next minute (or second, for a second hand).
  void _arm(DateTime from) {
    _timer?.cancel();
    final step = _seconds ? Duration.microsecondsPerSecond : Duration.microsecondsPerMinute;
    _timer = Timer(Duration(microseconds: step - from.microsecondsSinceEpoch % step), _tick);
  }

  void _tick() {
    if (!mounted) return;
    final now = widget.now();
    final moved = _seconds ? now.second != _time.second : now.minute != _time.minute;
    if (moved || now.difference(_time).abs() >= const Duration(minutes: 1)) setState(() => _time = now);
    _arm(now);
    _refresh(now);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _editing?.dispose();
    _lifecycle.dispose();
    super.dispose();
  }

  Widget _faceOf(String face) {
    final d = ClockData(
      time: _time,
      look: _look(face),
      session: widget.session,
      place: _store.place,
      weather: _weather,
      batteries: widget.session.widgets.batteries.value?.items ?? const [],
      onPickCity: _pickCity,
    );
    return switch (face) {
      'digital' => DigitalFace(d),
      'glow' => GlowFace(d),
      'night' => NightFace(d),
      'analog' => AnalogFace(d),
      'dial' => DialFace(d),
      'weather' => WeatherFace(d),
      'tiles' => TilesFace(d),
      'dash' => DashFace(d),
      _ => Builder(builder: (context) => _flip(context, d.look)),
    };
  }

  /// The laptop's batteries and controls, only while a face that shows them is up.
  Widget _feeds(Widget child) {
    final all = _editing != null;
    final face = _current;
    if (all || face == 'tiles') child = SystemWatch(session: widget.session, child: child);
    if (all || const ['weather', 'night'].contains(face)) {
      final inner = child;
      child = WidgetWatch(
        session: widget.session,
        kind: 'batteries',
        child: ValueListenableBuilder<Batteries?>(valueListenable: widget.session.widgets.batteries, builder: (context, _, _) => inner),
      );
    }
    return child;
  }

  // The same breathing room on every face: clear of the edges all round.
  static const _pad = EdgeInsets.symmetric(horizontal: 40, vertical: 24);

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: C.bg,
    child: LayoutBuilder(
      builder: (context, box) => _feeds(
        _editing == null
            ? GestureDetector(
                excludeFromSemantics: true, // keeps the time readable as one label
                onLongPress: _openEditor,
                child: ColoredBox(
                  color: C.bg,
                  child: Padding(padding: _pad, child: _faceOf(_current)),
                ),
              )
            : _editor(context, box.biggest),
      ),
    ),
  );

  /// The faces shrunk side by side (zooming out from the full screen as it
  /// opens), and under the one in the middle, its settings.
  Widget _editor(BuildContext context, Size page) {
    final t = Theme.of(context).textTheme;
    final controller = _editing!;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
      builder: (context, open, child) => Transform.scale(scale: 1.25 - 0.25 * open, child: child),
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final face = _shown;
          final layers = _layers(face);
          final layer = layers[_layer.clamp(0, layers.length - 1)];
          return Column(
            children: [
              Expanded(
                child: GestureDetector(
                  onVerticalDragEnd: _swipeLayer,
                  child: PageView.builder(
                    controller: controller,
                    itemCount: faces.length,
                    onPageChanged: (_) {
                      buzz();
                      setState(() {
                        _layer = 0;
                        _custom = false;
                      });
                    },
                    itemBuilder: (context, i) {
                      final id = faces.keys.elementAt(i);
                      return Semantics(
                        button: true,
                        label: '${faces[id]!.name} clock face',
                        excludeSemantics: true,
                        child: GestureDetector(
                          onTap: _closeEditor,
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(28),
                                border: Border.all(color: id == _current ? C.accent : C.line, width: 2),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(26),
                                child: FittedBox(
                                  child: SizedBox.fromSize(
                                    size: page,
                                    child: AbsorbPointer(
                                      child: Padding(padding: _pad, child: _faceOf(id)),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 200),
                curve: Curves.easeOutCubic,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
                  child: Row(
                    spacing: 16,
                    children: [
                      Expanded(child: _setting(context, face, layer)),
                      // where you are in the face's settings: a dot each
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          for (final (i, _) in layers.indexed)
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(shape: BoxShape.circle, color: i == _layer ? C.text : C.line),
                            ),
                        ],
                      ),
                      FilledButton(onPressed: _closeEditor, child: const Text('Done')),
                    ],
                  ),
                ),
              ),
              if (layer == 'face')
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text('Swipe sideways for faces, up for its settings', style: t.bodySmall!.copyWith(color: C.muted)),
                ),
            ],
          );
        },
      ),
    );
  }

  Widget _swatch(Color c, bool selected, String label, VoidCallback onTap) => Semantics(
    button: true,
    selected: selected,
    label: label,
    child: GestureDetector(
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: c,
          shape: BoxShape.circle,
          border: Border.all(color: selected ? C.text : Colors.transparent, width: 3),
        ),
      ),
    ),
  );

  void _openCustom(ClockLook look) {
    buzz();
    setState(() {
      _hsv = HSVColor.fromColor(look.colour);
      _custom = true;
    });
  }

  /// Hue, strength and brightness, each a strip to drag along: the face above
  /// changes as you go, and the colour is kept when you let go.
  Widget _customColour(String face, ClockLook look) {
    final t = Theme.of(context).textTheme;
    void set(HSVColor c, {bool save = false}) {
      _hsv = c;
      _setLook(face, look.copyWith(colour: c.toColor()), save: save);
    }

    void keep() => _store.save();
    final hue = [for (var h = 0; h <= 360; h += 60) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor()];
    return Row(
      spacing: 16,
      children: [
        Text('Colour', style: t.titleSmall),
        Expanded(
          child: ColourSlider(label: 'Hue', value: _hsv.hue / 360, colours: hue, onChanged: (v) => set(_hsv.withHue(v * 360)), onEnd: keep),
        ),
        Expanded(
          child: ColourSlider(
            label: 'Strength',
            value: _hsv.saturation,
            colours: [_hsv.withSaturation(0).toColor(), _hsv.withSaturation(1).toColor()],
            onChanged: (v) => set(_hsv.withSaturation(v)),
            onEnd: keep,
          ),
        ),
        Expanded(
          child: ColourSlider(label: 'Brightness', value: _hsv.value, colours: [_hsv.withValue(0).toColor(), _hsv.withValue(1).toColor()], onChanged: (v) => set(_hsv.withValue(v)), onEnd: keep),
        ),
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: _hsv.toColor(),
            shape: BoxShape.circle,
            border: Border.all(color: C.text, width: 3),
          ),
        ),
        IconButton(
          tooltip: 'Back to the colours',
          style: roundButton().copyWith(fixedSize: const WidgetStatePropertyAll(Size.square(36)), minimumSize: const WidgetStatePropertyAll(Size.square(36))),
          icon: const Icon(LucideIcons.check, size: 18),
          onPressed: () {
            keep();
            setState(() => _custom = false);
          },
        ),
      ],
    );
  }

  /// One of a face's settings: its name and the face's own, or the choices.
  Widget _setting(BuildContext context, String face, String layer) {
    final t = Theme.of(context).textTheme;
    final look = _look(face);
    switch (layer) {
      case 'colour':
        if (_custom) return _customColour(face, look);
        final colours = [faces[face]!.colour, ...palette.where((c) => c != faces[face]!.colour)];
        final inUse = colours.contains(look.colour);
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 16,
            children: [
              Text('Colour', style: t.titleSmall),
              // a custom colour already chosen shows too, selected
              if (!inUse) _swatch(look.colour, true, 'Custom colour in use', () => _openCustom(look)),
              for (final c in colours) _swatch(c, c == look.colour, 'Colour ${c.toARGB32().toRadixString(16)}', () => _setLook(face, look.copyWith(colour: c))),
              // any colour at all: the rainbow swatch opens the sliders
              Semantics(
                button: true,
                label: 'Custom colour',
                child: GestureDetector(
                  onTap: () => _openCustom(look),
                  child: Container(
                    width: 36,
                    height: 36,
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: SweepGradient(colors: [Color(0xFFFF453A), Color(0xFFFFD60A), Color(0xFF34C759), Color(0xFF64D2FF), Color(0xFF4F8CFF), Color(0xFFBF5AF2), Color(0xFFFF453A)]),
                    ),
                    child: const Icon(LucideIcons.pipette, size: 18, color: Colors.black),
                  ),
                ),
              ),
            ],
          ),
        );
      case 'hours':
        return Row(
          spacing: 16,
          children: [
            Text('Time', style: t.titleSmall),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'system', label: Text('Phone’s')),
                ButtonSegment(value: '12', label: Text('12-hour')),
                ButtonSegment(value: '24', label: Text('24-hour')),
              ],
              selected: {look.hours},
              showSelectedIcon: false,
              onSelectionChanged: (v) => _setLook(face, look.copyWith(hours: v.single)),
            ),
          ],
        );
      case 'tiles':
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            spacing: 8,
            children: [
              Text('Tiles', style: t.titleSmall),
              for (final MapEntry(key: id, value: name) in tileNames.entries)
                FilterChip(
                  label: Text(name),
                  selected: look.tiles.contains(id),
                  onSelected: (on) {
                    final tiles = [...look.tiles];
                    if (on) {
                      if (tiles.length >= 4) tiles.removeAt(0); // four fit: the oldest makes way
                      tiles.add(id);
                    } else {
                      tiles.remove(id);
                    }
                    _setLook(face, look.copyWith(tiles: tiles));
                  },
                ),
            ],
          ),
        );
      default:
        return Text(faces[face]!.name, style: t.titleMedium);
    }
  }

  /// The flip clock.
  Widget _flip(BuildContext context, ClockLook look) {
    final l = MaterialLocalizations.of(context);
    final h24 = look.h24(context);
    final time = TimeOfDay.fromDateTime(_time);
    // "Tue, Dec 1" (the app is English only).
    final [weekday, monthDay] = l.formatMediumDate(_time).split(', ');
    final hour = l.formatHour(time, alwaysUse24HourFormat: h24), minute = l.formatMinute(time);
    final period = h24 ? null : (time.period == DayPeriod.am ? l.anteMeridiemAbbreviation : l.postMeridiemAbbreviation);
    final words = Theme.of(context).textTheme.headlineLarge!.copyWith(fontWeight: FontWeight.w700);
    final digits = words.copyWith(fontSize: 200, height: 1, fontFeatures: tnum);
    final place = widget.session.store.place;
    final weather = _weather;

    return LayoutBuilder(
      builder: (context, box) {
        // the date and weather underneath, leaving the weather at least half the width
        final row = math.min((box.maxHeight * 0.2).clamp(48.0, 120.0), box.maxWidth * 0.1);
        final gap = (box.maxHeight * 0.05).clamp(12.0, 32.0);
        final cardH = box.maxHeight - row - gap;
        final cardW = math.min((box.maxWidth - gap) / 2, cardH * 1.2);
        final width = cardW * 2 + gap; // the date row lines up with the cards above it
        Widget card(String text, double width, {String? label, Color? colour, double height = 0}) => SizedBox(
          width: width,
          height: height == 0 ? row : height,
          child: FlipCard(
            text,
            label: label,
            style: digits.copyWith(color: colour ?? look.colour),
            labelStyle: words.copyWith(color: _soft),
          ),
        );
        return Center(
          child: SizedBox(
            width: width,
            child: Column(
              spacing: gap,
              children: [
                Expanded(
                  child: Semantics(
                    label: period == null ? '$hour:$minute' : '$hour:$minute $period',
                    excludeSemantics: true,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: gap,
                      children: [
                        card(hour, cardW, label: period, height: cardH),
                        card(minute, cardW, height: cardH),
                      ],
                    ),
                  ),
                ),
                SizedBox(
                  height: row,
                  child: Row(
                    spacing: gap,
                    children: [
                      // TUE  1  DEC, each on its own card
                      card(weekday.toUpperCase(), row * 1.5, colour: _deep),
                      card('${_time.day}', row * 1.15),
                      card(monthDay.split(' ').first.toUpperCase(), row * 1.5),
                      Expanded(
                        child: weather != null
                            ? GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: _pickCity,
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  spacing: gap * 0.75,
                                  children: [
                                    Flexible(
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            spacing: 8,
                                            children: [
                                              Flexible(
                                                child: Text(
                                                  place!.name,
                                                  style: words.copyWith(fontSize: row * 0.3, color: _deep),
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                ),
                                              ),
                                              Icon(LucideIcons.navigation, size: row * 0.2, color: _deep),
                                            ],
                                          ),
                                          Text(
                                            weather.sky ?? weather.outlook,
                                            style: words.copyWith(fontSize: row * 0.2, color: _soft),
                                            textAlign: TextAlign.end,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    card('${weather.temp.round()}°', row * 1.4),
                                  ],
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                spacing: 8,
                                children: [
                                  Flexible(
                                    child: ValueListenableBuilder(
                                      valueListenable: widget.session.laptop,
                                      builder: (context, laptop, _) => laptop == null
                                          ? const SizedBox.shrink()
                                          : Row(
                                              mainAxisAlignment: MainAxisAlignment.end,
                                              spacing: 8,
                                              children: [
                                                const Icon(LucideIcons.laptop, size: 20, color: _soft),
                                                Flexible(
                                                  child: Text(
                                                    laptop,
                                                    style: words.copyWith(fontSize: 20, color: _soft),
                                                    maxLines: 1,
                                                    overflow: TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              ],
                                            ),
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
                                    IconButton(
                                      tooltip: 'Change city',
                                      style: roundButton(),
                                      onPressed: _pickCity,
                                      icon: const Icon(LucideIcons.mapPin, size: 16, color: _soft),
                                    ),
                                ],
                              ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
