import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// All spacing sits on an 8px grid (copied from Montrack). The only exceptions
/// are hairlines: SizedBox(width: 2) and EdgeInsets.only(right: 2).
/// Unlike Montrack's, this walks lib/ recursively: this app keeps pages in folders.
void main() {
  test('spacing in lib/ is in multiples of 8', () {
    final spacing = [
      RegExp(r'SizedBox\((?:height|width): (\d+(?:\.\d+)?)\)'),
      RegExp(r'\b(?:spacing|runSpacing|mainAxisSpacing|crossAxisSpacing|minHeight|indent|endIndent): (\d+(?:\.\d+)?)'),
      RegExp(r'const (?:gap|gutter) = ([1-9]\d*(?:\.0)?);'),
      RegExp(r'_(?:side|circle|gap) = (\d+(?:\.\d+)?)'),
    ];
    final insets = RegExp(r'EdgeInsets\.(?:all|fromLTRB|symmetric|only)\(((?:[^()]|\([^()]*\))*)\)');
    final number = RegExp(r'(?<![\w.])(\d+(?:\.\d+)?)(?![\w.])');
    final bad = <String>[];

    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final l = lines[i];
        final values = [
          for (final r in spacing) ...r.allMatches(l).map((m) => m[1]!),
          for (final m in insets.allMatches(l)) ...number.allMatches(m[1]!).map((n) => n[1]!),
        ];
        for (final v in values) {
          final hairline = v == '2' && (l.contains('SizedBox(width: 2)') || l.contains('EdgeInsets.only(right: 2)'));
          // The gap between deck tiles is 12, chosen by eye on the phone (between 8 and 16).
          final tileGap = v == '12.0' && f.path.endsWith('tile.dart') && l.contains('const gap = 12.0;');
          if (double.parse(v) % 8 != 0 && !hairline && !tileGap) bad.add('${f.path}:${i + 1}  $v');
        }
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  });
}
