import 'dart:convert';
import 'dart:typed_data';

/// Splits a byte stream into UTF-8 lines on '\n', dropping a trailing '\r'.
/// Bytes are kept until a line is complete, so a character split across
/// chunks decodes whole.
class LineCodec {
  static const maxLine = 1048576;
  final _buf = BytesBuilder();

  /// Throws [FormatException] once a line passes [maxLine] bytes.
  List<String> add(List<int> chunk) {
    final bytes = chunk is Uint8List ? chunk : Uint8List.fromList(chunk);
    final lines = <String>[];
    var start = 0;
    while (true) {
      final nl = bytes.indexOf(0x0A, start);
      final end = nl < 0 ? bytes.length : nl;
      if (_buf.length + end - start > maxLine) throw const FormatException('Line longer than 1 MiB');
      _buf.add(Uint8List.sublistView(bytes, start, end));
      if (nl < 0) return lines;
      var line = _buf.takeBytes();
      if (line.isNotEmpty && line.last == 0x0D) line = Uint8List.sublistView(line, 0, line.length - 1);
      lines.add(utf8.decode(line, allowMalformed: true));
      start = nl + 1;
    }
  }
}
