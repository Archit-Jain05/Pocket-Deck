import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../hid.dart';
import '../look/look.dart';
import '../protocol/msg.dart';
import '../session.dart';

/// The laptop's keyboard on the phone. Ctrl, Shift, Alt and Win stay down for the
/// next key (tap again to let go; Win twice opens Start). Swipe up for the numpad.
/// The top corner button swaps to the phone's own keyboard, which may then be
/// used with the phone upright; the rest of the deck stays on its side.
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

const _pairNew = 'pair';

/// Held down, these go on repeating.
const _repeats = {'backspace', 'delete', 'left', 'right', 'up', 'down', 'pgup', 'pgdn', 'space'};

/// What each character the phone's keyboard types is, on the laptop (US layout).
final _typed = <String, String>{
  ' ': 'space',
  '\n': 'enter',
  for (final c in 'abcdefghijklmnopqrstuvwxyz'.split('')) ...{c: c, c.toUpperCase(): 'shift+$c'},
  for (final (i, c) in '1234567890'.split('').indexed) ...{c: c, '!@#\$%^&*()'[i]: 'shift+$c'},
  for (final (name, plain, shifted) in const [
    ('backtick', '`', '~'),
    ('minus', '-', '_'),
    ('equals', '=', '+'),
    ('lbracket', '[', '{'),
    ('rbracket', ']', '}'),
    ('backslash', '\\', '|'),
    ('semicolon', ';', ':'),
    ('quote', "'", '"'),
    ('comma', ',', '<'),
    ('period', '.', '>'),
    ('slash', '/', '?'),
  ]) ...{plain: name, shifted: 'shift+$name'},
};

/// Always in the phone's text box, so a Backspace in an empty one is still seen.
const _guard = '\u200b';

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
  var _phone = false;
  final _text = TextEditingController(text: _guard);
  var _last = _guard;
  final _bt = HidKeyboard.instance;

  /// Over Bluetooth when the phone is paired as a keyboard, else through the Desk app.
  void _send(String combo) => _bt.host.value != null ? _bt.send(combo) : widget.session.send(Keys(combo));

  @override
  void initState() {
    super.initState();
    _bt.host.addListener(_redraw);
  }

  void _redraw() => setState(() {});

  Future<void> _bluetooth() async {
    if (_bt.host.value != null) return _bt.stop();
    final messenger = ScaffoldMessenger.of(context);
    if (!await _bt.start()) {
      messenger.showSnackBar(const SnackBar(content: Text("Turn Bluetooth on and allow it. Some phones can't act as a keyboard.")));
      return;
    }
    final computers = await _bt.computers();
    if (!mounted) return;
    final pick = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Type over Bluetooth on'),
        children: [
          for (final c in computers) SimpleDialogOption(onPressed: () => Navigator.pop(context, c.address), child: Text(c.name)),
          SimpleDialogOption(onPressed: () => Navigator.pop(context, _pairNew), child: const Text('Pair a laptop…')),
        ],
      ),
    );
    if (pick == null) return;
    if (pick == _pairNew) {
      if (await _bt.pairing()) {
        messenger.showSnackBar(const SnackBar(
          duration: Duration(minutes: 2),
          showCloseIcon: true,
          content: Text('On the laptop: remove this phone from Bluetooth if it is listed, then Add device. Keep PocketDesk open.'),
        ));
      }
      return;
    }
    await _bt.connect(pick);
    await Future<void>.delayed(const Duration(seconds: 6));
    if (mounted && _bt.host.value == null) {
      messenger.showSnackBar(const SnackBar(content: Text("The laptop didn't accept the keyboard. Choose Pair a laptop and pair it again.")));
    }
  }

  /// Sends what changed in the phone's text box: Backspaces back to where the
  /// two differ, then the new characters (autocorrect can rewrite a whole word).
  // ponytail: only what a US keyboard can type; emoji and ₹ are dropped. Needs a "type text" message on the laptop to go further.
  void _changed(String now) {
    var same = 0;
    while (same < now.length && same < _last.length && now[same] == _last[same]) {
      same++;
    }
    for (var i = same; i < _last.length; i++) {
      _send('backspace');
    }
    for (final c in now.substring(same).split('')) {
      final key = _typed[c];
      if (key != null) _send(key);
    }
    _last = now;
    // Enter finishes what was being typed; a Backspace past the start eats the guard.
    if (now.substring(same).contains('\n') || !now.startsWith(_guard)) _clear();
  }

  /// Empties the preview only: nothing is pressed on the laptop.
  void _clear() {
    _text.value = const TextEditingValue(text: _guard, selection: TextSelection.collapsed(offset: 1));
    _last = _guard;
  }

  void _press(String key) {
    if (_mods.contains(key)) {
      // Win twice: the key itself (Start).
      if (key == 'win' && _held.contains('win')) _send('win');
      setState(() => _held.contains(key) ? _held.remove(key) : _held.add(key));
      return;
    }
    _send([..._mods.where(_held.contains), key].join('+'));
    if (_held.isNotEmpty) setState(_held.clear);
  }

  void _stopRepeat() => _repeat?.cancel();

  @override
  void dispose() {
    if (_phone) _upright(false);
    _stopRepeat();
    _bt.host.removeListener(_redraw);
    _text.dispose();
    super.dispose();
  }

  Widget _key(BuildContext context, _K k) {
    final down = _held.contains(k.key);
    final label = _held.contains('shift') ? (k.shifted ?? k.label) : k.label;
    final t = Theme.of(context).textTheme;
    Widget cap = Material(
      color: down ? C.accent : C.surface,
      borderRadius: BorderRadius.circular(8),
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

  void _upright(bool allowed) {
    widget.session.typingOnPhone.value = allowed;
    SystemChrome.setPreferredOrientations([if (allowed) DeviceOrientation.portraitUp, DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
  }

  Widget _toggle() => IconButton(
        tooltip: _phone ? 'Laptop keys' : "Phone's keyboard",
        style: IconButton.styleFrom(backgroundColor: C.surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(),
        icon: Icon(_phone ? LucideIcons.keyboard : LucideIcons.smartphone, size: 20, color: C.accent),
        onPressed: () => setState(() {
          _phone = !_phone;
          _held.clear();
          _clear();
          _upright(_phone);
        }),
      );

  Widget _btToggle() {
    final host = _bt.host.value;
    return IconButton(
      tooltip: host == null ? 'Bluetooth keyboard (works on the lock screen)' : 'Typing over Bluetooth on $host. Tap to stop',
      style: IconButton.styleFrom(backgroundColor: host == null ? C.surface : C.accent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(),
      icon: Icon(LucideIcons.bluetooth, size: 20, color: host == null ? C.accent : C.onAccent),
      onPressed: _bluetooth,
    );
  }

  /// A preview of what was typed, sitting right above the phone's keyboard.
  Widget _phoneInput() => Padding(
        padding: const EdgeInsets.all(8),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            spacing: 8,
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  autofocus: true,
                  minLines: 1,
                  maxLines: 3,
                  autocorrect: false,
                  enableSuggestions: false,
                  keyboardType: TextInputType.multiline,
                  decoration: InputDecoration(
                    hintText: 'Type here, it goes to the laptop',
                    filled: true,
                    fillColor: C.surface,
                    border: const OutlineInputBorder(borderSide: BorderSide.none, borderRadius: BorderRadius.all(Radius.circular(8))),
                    suffixIcon: IconButton(tooltip: 'Clear the preview', icon: const Icon(LucideIcons.x, size: 20), onPressed: _clear),
                  ),
                  onChanged: _changed,
                ),
              ),
              SizedBox.square(dimension: 48, child: _toggle()),
            ],
          ),
        ),
      );

  Widget _rows(BuildContext context, List<List<_K>> rows, {bool corner = false}) => Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          spacing: 8,
          children: [
            for (final row in rows)
              Expanded(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 8,
                  children: [
                    for (final k in row) _key(context, k),
                    if (corner && identical(row, rows.first)) ...[Expanded(flex: 4, child: _btToggle()), Expanded(flex: 4, child: _toggle())],
                  ],
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => _phone
      ? _phoneInput()
      : PageView(
          scrollDirection: Axis.vertical,
          children: [_rows(context, _keyboard, corner: true), _rows(context, _numpad)],
        );
}
