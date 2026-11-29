/// One connection to the laptop, whatever carries it (USB through adb, or Bluetooth).
abstract interface class Link {
  /// Lines from the laptop. Closes when the link drops.
  Stream<String> get lines;

  /// Sends one line; the newline is added.
  void send(String line);

  Future<void> close();
}
