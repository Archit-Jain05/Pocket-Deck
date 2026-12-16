import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The phone as a real Bluetooth keyboard (see HidKeyboard.kt): Windows takes it on the
/// lock screen and before sign-in, where the laptop's Desk app cannot type.
class HidKeyboard {
  HidKeyboard._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'host') host.value = call.arguments as String?;
    });
  }
  static final instance = HidKeyboard._();
  static const _channel = MethodChannel('deck/hid');

  /// The computer it is typing on; null when the Bluetooth keyboard is off.
  final host = ValueNotifier<String?>(null);

  /// False when the phone can't be a keyboard, or Bluetooth is off or not allowed.
  Future<bool> start() async {
    try {
      if (await const MethodChannel('deck/bt').invokeMethod<bool>('permission') != true) return false;
      return await _channel.invokeMethod<bool>('start') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<List<({String name, String address})>> computers() async => [
        for (final m in await _channel.invokeListMethod<Map<Object?, Object?>>('hosts') ?? const [])
          (name: m['name'] as String? ?? '${m['address']}', address: m['address'] as String),
      ];

  Future<void> connect(String address) => _channel.invokeMethod('connect', address);

  Future<void> stop() => _channel.invokeMethod('stop');

  /// Lets a new laptop find and pair the phone. Android drops the keyboard while its own
  /// box is up, so it is registered again afterwards.
  Future<bool> pairing() async => await _channel.invokeMethod<bool>('discoverable') == true && await start();

  void send(String combo) {
    final r = hidReport(combo);
    if (r != null) _channel.invokeMethod('key', [r.$1, r.$2]);
  }
}

const _modifierBits = {'ctrl': 0x01, 'shift': 0x02, 'alt': 0x04, 'win': 0x08};

/// USB HID usage codes for the key names the keyboard page uses.
final _usage = <String, int>{
  for (var i = 0; i < 26; i++) String.fromCharCode(97 + i): 0x04 + i,
  for (final (i, c) in '1234567890'.split('').indexed) c: 0x1e + i,
  'enter': 0x28, 'esc': 0x29, 'backspace': 0x2a, 'tab': 0x2b, 'space': 0x2c,
  'minus': 0x2d, 'equals': 0x2e, 'lbracket': 0x2f, 'rbracket': 0x30, 'backslash': 0x31,
  'semicolon': 0x33, 'quote': 0x34, 'backtick': 0x35, 'comma': 0x36, 'period': 0x37, 'slash': 0x38,
  'capslock': 0x39,
  for (var n = 1; n <= 12; n++) 'f$n': 0x39 + n,
  'printscreen': 0x46, 'insert': 0x49, 'home': 0x4a, 'pgup': 0x4b, 'delete': 0x4c, 'end': 0x4d, 'pgdn': 0x4e,
  'right': 0x4f, 'left': 0x50, 'down': 0x51, 'up': 0x52,
  'numlock': 0x53, 'numdivide': 0x54, 'nummultiply': 0x55, 'numsubtract': 0x56, 'numadd': 0x57,
  for (var n = 1; n <= 9; n++) 'num$n': 0x58 + n,
  'num0': 0x62, 'numdecimal': 0x63, 'menu': 0x65,
};

/// The modifier byte and key code for a combo such as `ctrl+shift+a`; a modifier on its own
/// (`win`) has key code 0. Null for a key a plain keyboard doesn't have.
(int, int)? hidReport(String combo) {
  var modifiers = 0, usage = 0;
  for (final part in combo.split('+')) {
    final bit = _modifierBits[part];
    if (bit != null) {
      modifiers |= bit;
    } else {
      final u = _usage[part];
      if (u == null) return null;
      usage = u;
    }
  }
  return (modifiers, usage);
}
