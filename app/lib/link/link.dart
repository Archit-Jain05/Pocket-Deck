import 'dart:async';

/// One connection to the laptop, whatever carries it (USB, Bluetooth, or Wi-Fi to a Mac).
abstract interface class Link {
  /// Lines from the laptop. Closes when the link drops.
  Stream<String> get lines;

  /// Sends one line; the newline is added.
  void send(String line);

  Future<void> close();
}

/// The first of [tries] to succeed; any that succeed later are handed to
/// [discard]. Fails with the last failure if none succeeds.
Future<T> firstOf<T>(List<Future<T>> tries, {required void Function(T) discard}) {
  final first = Completer<T>();
  var failed = 0;
  for (final f in tries) {
    f.then(
      (v) => first.isCompleted ? discard(v) : first.complete(v),
      onError: (Object e, StackTrace s) {
        if (++failed == tries.length && !first.isCompleted) first.completeError(e, s);
      },
    );
  }
  if (tries.isEmpty) first.completeError(StateError('nothing to try'));
  return first.future;
}
