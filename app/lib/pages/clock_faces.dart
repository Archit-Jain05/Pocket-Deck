/// The clock page's faces besides the flip clock, after the iPhone's StandBy
/// and a car's dashboard. Each fills whatever room it's given, on pure black,
/// in its chosen colour.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';
import '../weather.dart';
import 'batteries_page.dart' show batteryIcon;
import 'clock_look.dart';
import 'stats_parts.dart' show Smooth;

const _red = Color(0xFFFF453A);
const _green = Color(0xFF34C759);
const _grey = Color(0xFF2C2C2E);
const _dim = Color(0xFF8E8E93);

// Insets that grow with the face, so it looks the same at any size.
double _inset(double height) => height * 0.12;
double _pill(double height) => height * 0.04;

/// Everything a face may show.
class ClockData {
  const ClockData({required this.time, required this.look, required this.session, this.place, this.weather, this.batteries = const [], required this.onPickCity});
  final DateTime time;
  final ClockLook look;
  final Session session;
  final Place? place;
  final Weather? weather;
  final List<DeviceBattery> batteries;
  final VoidCallback onPickCity;
}

/// "TUE" for a time.
String weekday(DateTime t) => const ['MON', 'TUE', 'WED', 'THU', 'FRI', 'SAT', 'SUN'][t.weekday - 1];

/// "2:23" or "14:23", as the look says.
String clockText(BuildContext context, DateTime t, ClockLook look, {bool pad = false}) {
  final l = MaterialLocalizations.of(context);
  final h24 = look.h24(context);
  final time = TimeOfDay.fromDateTime(t);
  var hour = l.formatHour(time, alwaysUse24HourFormat: h24);
  if (pad && hour.length == 1) hour = '0$hour';
  return '$hour:${l.formatMinute(time)}';
}

IconData skyIcon(int? code) => switch (code ?? -1) {
  0 || 1 => LucideIcons.sun,
  2 => LucideIcons.cloudSun,
  45 || 48 => LucideIcons.cloudFog,
  >= 51 && <= 57 => LucideIcons.cloudDrizzle,
  (>= 61 && <= 67) || (>= 80 && <= 82) => LucideIcons.cloudRain,
  (>= 71 && <= 77) || 85 || 86 => LucideIcons.cloudSnow,
  >= 95 => LucideIcons.cloudLightning,
  _ => LucideIcons.cloud,
};

TextStyle bold(BuildContext context, double size, [Color colour = C.text, FontWeight weight = FontWeight.w700]) =>
    Theme.of(context).textTheme.headlineLarge!.copyWith(fontSize: size, height: 1, fontWeight: weight, color: colour, fontFeatures: tnum);

Paint _stroke(Color c, double width) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = width
  ..strokeCap = StrokeCap.round;

void _text(Canvas canvas, String text, Offset at, TextStyle s) {
  final p = TextPainter(
    text: TextSpan(text: text, style: s),
    textDirection: TextDirection.ltr,
  )..layout();
  p.paint(canvas, at - Offset(p.width / 2, p.height / 2));
}

// ---------------------------------------------------------------- weather

/// The city, the temperature large, the sky, today's high and low. Taps
/// choose the city.
class _WeatherBlock extends StatelessWidget {
  const _WeatherBlock(this.d, {required this.height});
  final ClockData d;
  final double height;

  @override
  Widget build(BuildContext context) {
    final h = height, w = d.weather, place = d.place;
    if (place == null) {
      return Center(
        child: TextButton.icon(onPressed: d.onPickCity, icon: const Icon(LucideIcons.mapPin, size: 20), label: const Text('Set a city for the weather')),
      );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: d.onPickCity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            spacing: 8,
            children: [
              Flexible(
                child: Text(place.name, style: bold(context, h * 0.1), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              Icon(LucideIcons.navigation, size: h * 0.07, color: C.text),
            ],
          ),
          SizedBox(height: h * 0.02),
          // the figure's own line box trimmed, so the sky sits close under it as on StandBy
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              w == null ? '—' : '${w.temp.round()}°',
              style: bold(context, h * 0.4, d.look.colour).copyWith(letterSpacing: -h * 0.01, height: 0.82),
              textHeightBehavior: const TextHeightBehavior(applyHeightToFirstAscent: false, applyHeightToLastDescent: false),
            ),
          ),
          if (w != null) ...[
            SizedBox(height: h * 0.06),
            Row(
              spacing: h * 0.025,
              children: [
                Icon(skyIcon(w.code), size: h * 0.075, color: C.text),
                Flexible(
                  child: Text(w.sky ?? w.outlook, style: bold(context, h * 0.07), maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
            ),
            SizedBox(height: h * 0.015),
            Text('H:${w.today.round()}°${w.low == null ? '' : '  L:${w.low!.round()}°'}', style: bold(context, h * 0.07, _dim)),
          ],
        ],
      ),
    );
  }
}

/// The weather, with four rings for the laptop's devices' batteries.
class WeatherFace extends StatelessWidget {
  const WeatherFace(this.d, {super.key});
  final ClockData d;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final h = box.maxHeight, side = math.min(h * 0.9, box.maxWidth * 0.4);
      return Row(
        spacing: 24,
        children: [
          Expanded(child: _WeatherBlock(d, height: h)),
          SizedBox(
            width: side,
            height: side,
            child: Column(
              spacing: side * 0.08,
              children: [
                for (var row = 0; row < 2; row++)
                  Expanded(
                    child: Row(
                      spacing: side * 0.08,
                      children: [for (var i = row * 2; i < row * 2 + 2; i++) Expanded(child: _Ring(i < d.batteries.length ? d.batteries[i] : null))],
                    ),
                  ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// One device's battery as a ring round its icon; an empty ring for none.
class _Ring extends StatelessWidget {
  const _Ring(this.battery);
  final DeviceBattery? battery;

  @override
  Widget build(BuildContext context) {
    final b = battery, level = b?.level;
    final colour = b == null ? _grey : (b.charging || (level ?? 100) > 20 ? _green : (level! > 10 ? C.watch : C.error));
    return Semantics(
      label: b == null ? null : '${b.name}: ${level == null ? 'unknown' : '$level%'}${b.charging ? ', charging' : ''}',
      child: AspectRatio(
        aspectRatio: 1,
        child: Smooth(
          b == null || level == null ? 0 : level / 100,
          builder: (context, part) => CustomPaint(
            painter: _RingPainter(part ?? 0, colour),
            child: b == null
                ? null
                : LayoutBuilder(
                    // inside the ring, clear of its stroke: the bolt stacked over the device
                    builder: (context, box) => Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        spacing: box.maxWidth * 0.02,
                        children: [
                          if (b.charging) Icon(LucideIcons.zap, size: box.maxWidth * 0.14, color: C.text),
                          Icon(batteryIcon(b.kind), size: box.maxWidth * 0.34, color: C.text),
                        ],
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter(this.part, this.colour);
  final double part;
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * 0.09;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(rect, 0, 2 * math.pi, false, _stroke(_grey, stroke));
    if (part > 0) canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * part.clamp(0.0, 1.0), false, _stroke(colour, stroke));
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.part != part || old.colour != colour;
}

/// The weather, with four of the laptop's controls as tiles: lit when on, and
/// a tap switches them.
class TilesFace extends StatelessWidget {
  const TilesFace(this.d, {super.key});
  final ClockData d;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final h = box.maxHeight, side = math.min(h * 0.92, box.maxWidth * 0.44);
      final tiles = [...d.look.tiles.take(4)];
      return Row(
        spacing: 24,
        children: [
          Expanded(child: _WeatherBlock(d, height: h)),
          SizedBox(
            width: side,
            height: side,
            child: ListenableBuilder(
              listenable: Listenable.merge([d.session.controls, d.session.volume]),
              builder: (context, _) => Column(
                spacing: side * 0.05,
                children: [
                  for (var row = 0; row < 2; row++)
                    Expanded(
                      child: Row(
                        spacing: side * 0.05,
                        children: [for (var i = row * 2; i < row * 2 + 2; i++) Expanded(child: i < tiles.length ? _ControlTile(d.session, tiles[i]) : const SizedBox())],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _ControlTile extends StatelessWidget {
  const _ControlTile(this.session, this.id);
  final Session session;
  final String id;

  Future<void> _radio(BuildContext context, String op, String name, bool on) async {
    if (!on) return session.send(SystemCmd(op, 1));
    // turning a radio off can cut the phone's own link: ask first
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Turn off $name?'),
        content: Text('If this phone reaches the laptop over $name, it will lose it and can’t turn $name back on.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Turn off')),
        ],
      ),
    );
    if (sure == true) session.send(SystemCmd(op, 0));
  }

  @override
  Widget build(BuildContext context) {
    final s = session.controls.value, v = session.volume.value;
    final wifi = s?.wifi, bt = s?.bluetooth, mic = s?.micMuted, saver = s?.batterySaver;
    final (bool? on, String state, IconData icon, VoidCallback? tap) = switch (id) {
      'wifi' => (wifi, wifi == true ? s?.network ?? 'On' : 'Off', wifi == false ? LucideIcons.wifiOff : LucideIcons.wifi, wifi == null ? null : () => _radio(context, 'wifi', 'Wi-Fi', wifi)),
      'bluetooth' => (bt, bt == true ? 'On' : 'Off', LucideIcons.bluetooth, bt == null ? null : () => _radio(context, 'bluetooth', 'Bluetooth', bt)),
      'mic' => (
        mic == null ? null : !mic,
        mic == true ? 'Muted' : 'On',
        mic == true ? LucideIcons.micOff : LucideIcons.mic,
        mic == null ? null : () => session.send(SystemCmd('mic_mute', mic ? 0 : 1)),
      ),
      'mute' => (
        v == null ? null : !v.muted,
        v == null ? '' : (v.muted ? 'Muted' : '${(v.level * 100).round()}%'),
        v?.muted == true ? LucideIcons.volumeX : LucideIcons.volume2,
        () => session.send(const VolumeCmd(op: 'mute')),
      ),
      'saver' => (saver, saver == true ? 'On' : 'Off', LucideIcons.batteryMedium, null), // Windows lets it be read, not switched
      _ => (null, '', LucideIcons.battery, null),
    };
    final lit = on == true;
    final ink = lit ? Colors.black : C.text;
    return Semantics(
      button: tap != null,
      label: '${tileNames[id]}: ${on == null ? 'unavailable' : state}',
      excludeSemantics: true,
      child: Material(
        color: lit ? const Color(0xFFF2F2F7) : _grey,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: tap,
          child: LayoutBuilder(
            builder: (context, box) => Padding(
              padding: EdgeInsets.all(_inset(box.maxHeight)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: box.maxHeight * 0.24, color: lit ? const Color(0xFFFF9F0A) : _dim),
                  const Spacer(),
                  Text(tileNames[id]!, style: bold(context, box.maxHeight * 0.14, ink, FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
                  Text(on == null ? '—' : state, style: bold(context, box.maxHeight * 0.13, lit ? Colors.black54 : _dim, FontWeight.w500), maxLines: 1, overflow: TextOverflow.ellipsis),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- analog

/// A dial that fills the screen: hour rays running out to the edges, minute
/// ticks round them, 12 3 6 9, the date, and three hands.
class AnalogFace extends StatelessWidget {
  const AnalogFace(this.d, {super.key});
  final ClockData d;

  @override
  Widget build(BuildContext context) => Semantics(
    label: MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(d.time)),
    child: CustomPaint(painter: _Wide(d.time, d.look.colour, bold(context, 1)), size: Size.infinite),
  );
}

void _hands(Canvas canvas, Offset c, double r, DateTime time, Color accent) {
  final s = time.second.toDouble(), m = time.minute + s / 60, h = time.hour % 12 + m / 60;
  void hand(double turns, double length, double width) {
    final a = turns * 2 * math.pi, d = Offset(math.sin(a), -math.cos(a));
    // a thin stem from the pin, then the blade, as StandBy's
    canvas.drawLine(c, c + d * r * 0.14, _stroke(C.text, width * 0.4));
    canvas.drawLine(c + d * r * 0.14, c + d * length, _stroke(C.text, width));
  }

  hand(h / 12, r * 0.52, r * 0.055);
  hand(m / 60, r * 0.86, r * 0.055);
  final sa = s / 60 * 2 * math.pi, sd = Offset(math.sin(sa), -math.cos(sa));
  canvas.drawLine(c - sd * r * 0.16, c + sd * r * 0.92, _stroke(accent, r * 0.014));
  canvas.drawCircle(c, r * 0.036, Paint()..color = accent);
  canvas.drawCircle(c, r * 0.014, Paint()..color = C.bg);
}

class _Wide extends CustomPainter {
  _Wide(this.time, this.accent, this.style);
  final DateTime time;
  final Color accent;
  final TextStyle style;

  /// Where a ray from the middle at [angle] (0 at 12, clockwise) leaves [r].
  static Offset _out(Rect r, double angle) {
    final d = Offset(math.sin(angle), -math.cos(angle));
    final sx = d.dx == 0 ? double.infinity : (r.width / 2) / d.dx.abs();
    final sy = d.dy == 0 ? double.infinity : (r.height / 2) / d.dy.abs();
    return r.center + d * math.min(sx, sy);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final unit = size.shortestSide;
    final edge = (Offset.zero & size).deflate(unit * 0.03);
    Rect scaled(double f) => Rect.fromCenter(center: c, width: edge.width * f, height: edge.height * f);
    final rayStart = scaled(0.62), tickStart = edge.deflate(unit * 0.035), numbers = scaled(0.5);
    for (var i = 0; i < 60; i++) {
      final a = i * math.pi / 30;
      if (i % 5 == 0) {
        canvas.drawLine(_out(rayStart, a), _out(edge, a), _stroke(_dim, unit * 0.008));
      } else {
        canvas.drawLine(_out(tickStart, a), _out(edge, a), _stroke(const Color(0xFF48484A), unit * 0.005));
      }
    }
    for (final (n, a) in const [(12, 0.0), (3, math.pi / 2), (6, math.pi), (9, 3 * math.pi / 2)]) {
      _text(canvas, '$n', _out(numbers, a), style.copyWith(fontSize: unit * 0.14));
    }
    _text(canvas, '${weekday(time)} ${time.day}', Offset(c.dx + numbers.width * 0.33, c.dy), style.copyWith(fontSize: unit * 0.055, color: _red));
    _hands(canvas, c, unit * 0.5, time, accent);
  }

  @override
  bool shouldRepaint(_Wide old) => old.time != time || old.accent != accent;
}

/// A round dial with all twelve hours on the left, the weather on the right.
class DialFace extends StatelessWidget {
  const DialFace(this.d, {super.key});
  final ClockData d;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => Row(
      spacing: 32,
      children: [
        SizedBox.square(
          dimension: math.min(box.maxHeight, box.maxWidth * 0.5),
          child: Semantics(
            label: MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(d.time)),
            child: CustomPaint(painter: _Round(d.time, d.look.colour, bold(context, 1), d.place?.name)),
          ),
        ),
        // a little in from the dial, so the temperature sits clear of it
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(left: 72),
            child: _WeatherBlock(d, height: box.maxHeight),
          ),
        ),
      ],
    ),
  );
}

class _Round extends CustomPainter {
  _Round(this.time, this.accent, this.style, this.city);
  final DateTime time;
  final Color accent;
  final TextStyle style;
  final String? city;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.shortestSide / 2;
    canvas.drawCircle(c, r, Paint()..color = const Color(0xFF1C1C1E));
    for (var i = 0; i < 60; i++) {
      final a = i * math.pi / 30, d = Offset(math.sin(a), -math.cos(a));
      final major = i % 5 == 0;
      canvas.drawLine(c + d * r * (major ? 0.86 : 0.9), c + d * r * 0.95, _stroke(major ? C.text : _dim, r * (major ? 0.016 : 0.008)));
    }
    for (var n = 1; n <= 12; n++) {
      final a = n * math.pi / 6;
      _text(canvas, '$n', c + Offset(math.sin(a), -math.cos(a)) * r * 0.72, style.copyWith(fontSize: r * 0.17, fontWeight: FontWeight.w500));
    }
    if (city != null && city!.isNotEmpty) {
      _text(canvas, city!.substring(0, math.min(3, city!.length)).toUpperCase(), c - Offset(0, r * 0.33), style.copyWith(fontSize: r * 0.1, color: _dim));
    }
    _hands(canvas, c, r * 0.9, time, accent);
  }

  @override
  bool shouldRepaint(_Round old) => old.time != time || old.accent != accent || old.city != city;
}

// ---------------------------------------------------------------- digital

/// The time as large as it goes, with the weekday, date and temperature beside it.
class DigitalFace extends StatelessWidget {
  const DigitalFace(this.d, {super.key});
  final ClockData d;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = box.maxHeight * 0.13;
      return Row(
        spacing: box.maxHeight * 0.1,
        children: [
          Expanded(
            child: FittedBox(child: Text(clockText(context, d.time, d.look), style: bold(context, 400, d.look.colour).copyWith(letterSpacing: -8, height: 1.05))),
          ),
          Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: box.maxHeight * 0.02,
            children: [
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: '${weekday(d.time)} ', style: bold(context, side, d.look.colour)),
                    TextSpan(text: '${d.time.day}', style: bold(context, side)),
                  ],
                ),
              ),
              if (d.weather != null) Text('${d.weather!.temp.round()}°', style: bold(context, side)),
            ],
          ),
        ],
      );
    },
  );
}

/// Big round digits in see-through colour, overlapping, with two pale dots
/// between the hours and minutes.
class GlowFace extends StatelessWidget {
  const GlowFace(this.d, {super.key});
  final ClockData d;

  @override
  Widget build(BuildContext context) {
    final text = clockText(context, d.time, d.look, pad: true);
    final [hours, minutes] = text.split(':');
    final colour = d.look.colour;
    final dot = Color.lerp(colour, Colors.white, 0.6)!.withValues(alpha: 0.85);
    return Semantics(
      label: text,
      excludeSemantics: true,
      child: FittedBox(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (i, ch) in hours.split('').indexed) _glyph(context, ch, colour, i),
            Column(
              mainAxisSize: MainAxisSize.min,
              spacing: 88,
              children: [
                for (var i = 0; i < 2; i++)
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                  ),
              ],
            ),
            for (final (i, ch) in minutes.split('').indexed) _glyph(context, ch, colour, i + 2),
          ],
        ),
      ),
    );
  }

  /// One digit, pulled into its neighbour, each a little lighter than the last.
  Widget _glyph(BuildContext context, String ch, Color colour, int i) => Transform.translate(
    offset: Offset(i.isEven ? 24 : -24, 0),
    child: Text(
      ch,
      // tabular, so a narrow 1 doesn't pull the time off centre
      style: Theme.of(
        context,
      ).textTheme.displayLarge!.copyWith(fontSize: 420, height: 1, fontWeight: FontWeight.w800, fontFeatures: tnum, color: Color.lerp(colour, Colors.white, i * 0.08)!.withValues(alpha: 0.82)),
    ),
  );
}

/// A quiet bedside face: the time in a warm colour, and two small pills under
/// it, the date and the first device's battery.
class NightFace extends StatelessWidget {
  const NightFace(this.d, {super.key});
  final ClockData d;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final colour = d.look.colour, h = box.maxHeight;
      final dark = Color.lerp(colour, Colors.black, 0.86)!;
      final b = d.batteries.isEmpty ? null : d.batteries.first;
      Widget pill(List<Widget> children) => Container(
        height: h * 0.17,
        width: h * 0.46,
        padding: EdgeInsets.symmetric(horizontal: _pill(h)),
        decoration: BoxDecoration(color: dark, borderRadius: BorderRadius.circular(h * 0.05)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, spacing: h * 0.03, children: children),
      );
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            height: h * 0.5,
            child: FittedBox(child: Text(clockText(context, d.time, d.look, pad: true), style: bold(context, 300, colour, FontWeight.w400))),
          ),
          SizedBox(height: h * 0.06),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            spacing: h * 0.04,
            children: [
              pill([
                Container(
                  width: h * 0.04,
                  height: h * 0.04,
                  decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
                ),
                Flexible(
                  child: FittedBox(child: Text('${weekday(d.time)} ${d.time.day}', style: bold(context, h * 0.07, colour, FontWeight.w500))),
                ),
              ]),
              pill([
                SizedBox.square(
                  dimension: h * 0.09,
                  child: CustomPaint(painter: _RingPainter(b?.level == null ? 0 : b!.level! / 100, colour)),
                ),
                Flexible(
                  child: FittedBox(child: Text(b?.level == null ? '—' : '${b!.level}%', style: bold(context, h * 0.07, colour, FontWeight.w500))),
                ),
              ]),
            ],
          ),
        ],
      );
    },
  );
}

// ---------------------------------------------------------------- dashboard

/// The laptop as a car's dashboard: the processor on a big speedometer in the
/// middle, the battery and memory on smaller gauges either side, and bars for
/// the temperatures and the graphics card along the bottom; the time on top.
class DashFace extends StatelessWidget {
  const DashFace(this.d, {super.key});
  final ClockData d;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([d.session.stats, d.session.system]),
    builder: (context, _) {
      final s = d.session.stats.value, sys = d.session.system.value;
      final accent = d.look.colour;
      final ram = s == null || s.ramTotal == 0 ? null : s.ramUsed / s.ramTotal * 100;
      final battery = sys?.battery?.percent;
      return LayoutBuilder(
        builder: (context, box) {
          final h = box.maxHeight;
          // the needle's arc and the figure slide to each new reading
          Widget gauge(String label, double? value, String unit, double size, {bool big = false}) => SizedBox.square(
            dimension: size,
            child: Smooth(
              value,
              builder: (context, v) => CustomPaint(
                painter: _Gauge(v, accent, bold(context, 1), big: big),
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(label, style: bold(context, size * 0.07, _dim, FontWeight.w500)),
                      Text(v == null ? '—' : '${v.round()}', style: bold(context, size * (big ? 0.26 : 0.2))),
                      Text(unit, style: bold(context, size * 0.07, _dim, FontWeight.w500)),
                    ],
                  ),
                ),
              ),
            ),
          );
          Widget bar(String label, double? part, String value, Color colour) => Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: h * 0.02,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Smooth(
                    part ?? 0,
                    builder: (context, p) => LinearProgressIndicator(value: (p ?? 0).clamp(0.0, 1.0), minHeight: h * 0.025, color: colour, backgroundColor: _grey),
                  ),
                ),
                Row(
                  children: [
                    Expanded(
                      child: Text(label, style: bold(context, h * 0.045, _dim, FontWeight.w500), maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    Text(value, style: bold(context, h * 0.045, colour, FontWeight.w600)),
                  ],
                ),
              ],
            ),
          );
          final cpuTemp = s?.cpuTemp, gpuTemp = s?.gpuTemp, gpu = s?.gpu;
          return Column(
            spacing: h * 0.04,
            children: [
              Row(
                spacing: 16,
                children: [
                  Text('${d.time.month}/${d.time.day}', style: bold(context, h * 0.055, C.text, FontWeight.w500)),
                  Text(clockText(context, d.time, d.look), style: bold(context, h * 0.055, C.text, FontWeight.w500)),
                ],
              ),
              Expanded(
                child: Row(
                  children: [
                    Expanded(child: Center(child: gauge('Battery', battery, '%', h * 0.42))),
                    gauge('CPU', s?.cpu, '%', h * 0.7, big: true),
                    Expanded(child: Center(child: gauge('Memory', ram, '%', h * 0.42))),
                  ],
                ),
              ),
              Row(
                spacing: h * 0.08,
                children: [
                  bar('CPU temp', cpuTemp == null ? null : cpuTemp / 100, cpuTemp == null ? '—' : '${cpuTemp.round()}°', cpuTemp != null && cpuTemp >= 85 ? _red : accent),
                  bar('GPU', gpu == null ? null : gpu / 100, gpu == null ? '—' : '${gpu.round()}%', _green),
                  bar('GPU temp', gpuTemp == null ? null : gpuTemp / 100, gpuTemp == null ? '—' : '${gpuTemp.round()}°', gpuTemp != null && gpuTemp >= 85 ? _red : const Color(0xFFFF6B6B)),
                ],
              ),
            ],
          );
        },
      );
    },
  );
}

/// A speedometer: ticks round three quarters of a circle, numbered every 20 on
/// the big one, and the arc filled to [value] of 100.
class _Gauge extends CustomPainter {
  _Gauge(this.value, this.accent, this.style, {this.big = false});
  final double? value;
  final Color accent;
  final TextStyle style;
  final bool big;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.shortestSide / 2;
    const start = 0.75 * math.pi, sweep = 1.5 * math.pi;
    final rect = Rect.fromCircle(center: c, radius: r * 0.92);
    canvas.drawArc(rect, start, sweep, false, _stroke(_grey, r * 0.05));
    if (value != null) canvas.drawArc(rect, start, sweep * (value! / 100).clamp(0.0, 1.0), false, _stroke(accent, r * 0.05));
    final ticks = big ? 50 : 20;
    for (var i = 0; i <= ticks; i++) {
      final a = start + sweep * i / ticks, d = Offset(math.cos(a), math.sin(a));
      final major = i % 5 == 0;
      canvas.drawLine(c + d * r * (major ? 0.74 : 0.79), c + d * r * 0.84, _stroke(major ? C.text : _dim, r * (major ? 0.014 : 0.008)));
      if (big && i % 10 == 0) _text(canvas, '${i * 2}', c + d * r * 0.63, style.copyWith(fontSize: r * 0.08, color: _dim, fontWeight: FontWeight.w500));
    }
  }

  @override
  bool shouldRepaint(_Gauge old) => old.value != value || old.accent != accent;
}
