import 'dart:async';

import 'package:flutter/material.dart';

import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';

/// The laptop's keyboard on the phone. Ctrl, Shift, Alt and Win stay down for the
/// next key (tap again to let go; Win twice opens Start). Swipe up for the numpad.
class KeyboardPage extends StatefulWidget {
  const KeyboardPage({super.key, required this.session});
  final Session session;

  @override
  State<KeyboardPage> createState() => _KeyboardPageState();
}

/// One key: what's printed on it, what the laptop is asked to press, its width
/// (4 is a letter key), and what Shift makes of it.
class _K {
  const _K(this.label, this.key, [this.w = 4, this.shifted]);
  final String label, key;
  final int w;
  final String? shifted;
}

const _mods = ['ctrl', 'alt', 'shift', 'win'];

/// Held down, these go on repeating.
const _repeats = {'backspace', 'delete', 'left', 'right', 'up', 'down', 'pgup', 'pgdn', 'space'};

List<_K> _letters(String s) => [for (final c in s.split('')) _K(c.toUpperCase(), c)];

final _keyboard = <List<_K>>[
  [const _K('Esc', 'esc'), for (var n = 1; n <= 12; n++) _K('F$n', 'f$n'), const _K('PrtSc', 'printscreen'), const _K('Del', 'delete')],
  [
    const _K('`', 'backtick', 4, '~'),
    for (final (i, c) in '1234567890'.split('').indexed) _K(c, c, 4, '!@#\$%^&*()'[i]),
    const _K('-', 'minus', 4, '_'),
    const _K('=', 'equals', 4, '+'),
    const _K('Backspace', 'backspace', 8),
  ],
  [const _K('Tab', 'tab', 6), ..._letters('qwertyuiop'), const _K('[', 'lbracket', 4, '{'), const _K(']', 'rbracket', 4, '}'), const _K('\\', 'backslash', 6, '|')],
  [const _K('Caps', 'capslock', 7), ..._letters('asdfghjkl'), const _K(';', 'semicolon', 4, ':'), const _K("'", 'quote', 4, '"'), const _K('Enter', 'enter', 9)],
  [const _K('Shift', 'shift', 9), ..._letters('zxcvbnm'), const _K(',', 'comma', 4, '<'), const _K('.', 'period', 4, '>'), const _K('/', 'slash', 4, '?'), const _K('↑', 'up'), const _K('Shift', 'shift', 7)],
  [
    const _K('Ctrl', 'ctrl', 5),
    const _K('Win', 'win', 5),
    const _K('Alt', 'alt', 5),
    const _K('Space', 'space', 24),
    const _K('Alt', 'alt'),
    const _K('Menu', 'menu'),
    const _K('Ctrl', 'ctrl'),
    const _K('←', 'left'),
    const _K('↓', 'down'),
    const _K('→', 'right'),
  ],
];

const _numpad = <List<_K>>[
  [_K('Num', 'numlock'), _K('/', 'numdivide'), _K('*', 'nummultiply'), _K('-', 'numsubtract'), _K('Home', 'home'), _K('PgUp', 'pgup')],
  [_K('7', 'num7'), _K('8', 'num8'), _K('9', 'num9'), _K('+', 'numadd'), _K('End', 'end'), _K('PgDn', 'pgdn')],
  [_K('4', 'num4'), _K('5', 'num5'), _K('6', 'num6'), _K('Backspace', 'backspace'), _K('Ins', 'insert'), _K('Del', 'delete')],
  [_K('1', 'num1'), _K('2', 'num2'), _K('3', 'num3'), _K('Enter', 'enter', 12)],
  [_K('0', 'num0', 8), _K('.', 'numdecimal'), _K('Tab', 'tab'), _K('Esc', 'esc'), _K('Space', 'space')],
];

class _KeyboardPageState extends State<KeyboardPage> {
  final _held = <String>{};
  Timer? _repeat;

  void _press(String key) {
    if (_mods.contains(key)) {
      // Win twice: the key itself (Start).
      if (key == 'win' && _held.contains('win')) widget.session.send(const Keys('win'));
      setState(() => _held.contains(key) ? _held.remove(key) : _held.add(key));
      return;
    }
    widget.session.send(Keys([..._mods.where(_held.contains), key].join('+')));
    if (_held.isNotEmpty) setState(_held.clear);
  }

  void _stopRepeat() => _repeat?.cancel();

  @override
  void dispose() {
    _stopRepeat();
    super.dispose();
  }

  Widget _key(BuildContext context, _K k) {
    final down = _held.contains(k.key);
    final label = _held.contains('shift') ? (k.shifted ?? k.label) : k.label;
    final t = Theme.of(context).textTheme;
    Widget cap = Material(
      color: down ? C.accent : C.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: const BorderSide(color: C.edge),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _press(k.key),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: t.titleMedium!.copyWith(color: down ? C.onAccent : C.text)),
          ),
        ),
      ),
    );
    if (_repeats.contains(k.key)) {
      cap = GestureDetector(
        onLongPressStart: (_) {
          _press(k.key);
          _repeat = Timer.periodic(const Duration(milliseconds: 60), (_) => _press(k.key));
        },
        onLongPressEnd: (_) => _stopRepeat(),
        onLongPressCancel: _stopRepeat,
        child: cap,
      );
    }
    return Expanded(flex: k.w, child: cap);
  }

  Widget _rows(BuildContext context, List<List<_K>> rows) => Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          spacing: 8,
          children: [
            for (final row in rows)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [for (final k in row) _key(context, k)],
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => PageView(
        scrollDirection: Axis.vertical,
        children: [_rows(context, _keyboard), _rows(context, _numpad)],
      );
}
