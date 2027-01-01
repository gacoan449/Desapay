import 'dart:convert';

/// Safely accumulates partial JSON fragments emitted for streamed tool arguments.
class JsonAccumulator {
  final StringBuffer _buffer = StringBuffer();
  int _length = 0;
  void add(String fragment) { _buffer.write(fragment); _length += fragment.length; }
  String get value => _buffer.toString();
  bool get isEmpty => _length == 0;
  bool get isComplete {
    final source = value.trim();
    if (source.isEmpty) return false;
    try { _scan(source); return true; } on FormatException { return false; }
  }
  Map<String, dynamic>? tryDecodeObject() {
    if (!isComplete) return null;
    try {
      final decoded = _decode(value.trim());
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    } catch (_) { return null; }
  }
  dynamic _decode(String source) => jsonDecode(source);
  void _scan(String source) {
    var depth = 0, inString = false, escaped = false;
    for (final rune in source.runes) {
      final c = String.fromCharCode(rune);
      if (inString) { if (escaped) { escaped = false; } else if (c.codeUnitAt(0) == 92) { escaped = true; } else if (c == '"') { inString = false; } }
      else if (c == '"') { inString = true; }
      else if (c == '{' || c == '[') { depth++; }
      else if (c == '}' || c == ']') { depth--; if (depth < 0) throw const FormatException(); }
    }
    if (inString || depth != 0) throw const FormatException();
    jsonDecode(source);
  }
}
