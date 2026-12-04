/// The clock's faces and what can be set on each: a colour, 12- or 24-hour
/// time, and (on the tiles face) which of the laptop's controls it shows.
library;

import 'package:flutter/material.dart';

/// A face: its name, its own colour, and which settings it has.
class FaceInfo {
  const FaceInfo(this.name, this.colour, {this.time = true, this.tiles = false});
  final String name;
  final Color colour;
  final bool time, tiles;
}

/// In the editor's order.
const faces = {
  'flip': FaceInfo('Flip', Color(0xFFDCEBFF)),
  'digital': FaceInfo('Digital', Color(0xFF8AB8F5)),
  'glow': FaceInfo('Glow', Color(0xFFFF5A6E)),
  'night': FaceInfo('Night', Color(0xFFF2C38B)),
  'analog': FaceInfo('Analog', Color(0xFFFF9F0A), time: false),
  'dial': FaceInfo('Dial and weather', Color(0xFFFF9F0A), time: false),
  'weather': FaceInfo('Weather', Color(0xFFFFFFFF), time: false),
  'tiles': FaceInfo('Weather and controls', Color(0xFFFFFFFF), time: false, tiles: true),
  'dash': FaceInfo('Dashboard', Color(0xFF4F8CFF)),
};

/// The colours to choose from; the face's own comes first.
const palette = [
  Color(0xFFFFFFFF),
  Color(0xFF8AB8F5),
  Color(0xFF4F8CFF),
  Color(0xFF64D2FF),
  Color(0xFF34C759),
  Color(0xFFF2C38B),
  Color(0xFFFF9F0A),
  Color(0xFFFF5A6E),
  Color(0xFFBF5AF2),
];

/// The laptop controls a tile can be, with their names.
const tileNames = {'wifi': 'Wi-Fi', 'bluetooth': 'Bluetooth', 'mic': 'Mic', 'mute': 'Sound', 'saver': 'Battery saver', 'battery': 'Battery'};
const defaultTiles = ['wifi', 'bluetooth', 'mic', 'mute'];

/// One face's settings as saved: {colour: 0xAARRGGBB?, hours: system|12|24, tiles: [...]}.
class ClockLook {
  const ClockLook({required this.colour, required this.hours, required this.tiles});
  final Color colour;
  final String hours; // system, 12 or 24
  final List<String> tiles;

  factory ClockLook.of(String face, Map<String, Object?>? saved) {
    final info = faces[face] ?? faces['flip']!;
    final colour = saved?['colour'];
    final hours = saved?['hours'];
    final tiles = saved?['tiles'];
    return ClockLook(
      colour: colour is int ? Color(colour) : info.colour,
      hours: hours is String && const ['system', '12', '24'].contains(hours) ? hours : 'system',
      tiles: tiles is List ? [for (final t in tiles) if (t is String && tileNames.containsKey(t)) t] : defaultTiles,
    );
  }

  Map<String, Object?> toJson() => {'colour': colour.toARGB32(), 'hours': hours, 'tiles': tiles};

  ClockLook copyWith({Color? colour, String? hours, List<String>? tiles}) =>
      ClockLook(colour: colour ?? this.colour, hours: hours ?? this.hours, tiles: tiles ?? this.tiles);

  /// Whether to show 24-hour time, given the phone's own setting.
  bool h24(BuildContext context) => hours == 'system' ? MediaQuery.alwaysUse24HourFormatOf(context) : hours == '24';
}
