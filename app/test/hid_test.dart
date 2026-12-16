import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pocketdesk/hid.dart';

void main() {
  test('every key on the keyboard page has a Bluetooth key code', () {
    final page = File('lib/pages/keyboard_page.dart').readAsStringSync();
    final keys = {
      for (final m in RegExp(r"_K\('(?:[^'\\]|\\.)*'|" r'_K\("(?:[^"\\]|\\.)*"').allMatches(page)) m.start,
    };
    expect(keys, isNotEmpty);
    final names = RegExp(r'''_K\((?:'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"), '([a-z0-9]+)'\s*[,)]''').allMatches(page).map((m) => m[1]!).toSet();
    expect(names.length, greaterThan(30));
    for (final name in [...names, ...'abcdefghijklmnopqrstuvwxyz1234567890'.split(''), for (var n = 1; n <= 12; n++) 'f$n']) {
      expect(hidReport(name), isNotNull, reason: name);
    }
  });

  test('combos carry their modifiers', () {
    expect(hidReport('a'), (0, 0x04));
    expect(hidReport('shift+1'), (0x02, 0x1e));
    expect(hidReport('ctrl+alt+delete'), (0x05, 0x4c));
    expect(hidReport('win'), (0x08, 0));
    expect(hidReport('€'), isNull);
  });
}
