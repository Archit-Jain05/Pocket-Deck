import '../session.dart';
import 'link.dart';

/// The cable first, always; then the Bluetooth device chosen on the connect screen, if any.
Future<Link> openLink(Store store, {required Future<Link> Function() usb, required Future<Link> Function(String address) bluetooth}) async {
  try {
    return await usb();
  } catch (_) {
    final address = store.btAddress;
    if (address == null) rethrow;
    return bluetooth(address);
  }
}
