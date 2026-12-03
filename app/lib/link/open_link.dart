import '../protocol/msg.dart' show WifiInfo;
import '../session.dart';
import 'link.dart';

/// The cable, and Wi-Fi once the laptop has said where it is on the network
/// (a Mac does, over the cable), tried together: whichever answers first.
/// Then Bluetooth: the device chosen on the connect screen (Android), or the
/// service the Mac said it advertises (iPhone), if any.
Future<Link> openLink(
  Store store, {
  required Future<Link> Function() usb,
  Future<Link> Function(WifiInfo)? wifi,
  required Future<Link> Function(String address) bluetooth,
}) async {
  try {
    final w = store.wifi;
    return await (w == null || wifi == null ? usb() : firstOf([usb(), wifi(w)], discard: (l) => l.close()));
  } catch (_) {
    final address = store.btAddress ?? store.bluetooth;
    if (address == null) rethrow;
    return bluetooth(address);
  }
}
