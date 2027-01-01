import 'dart:async';
import 'dart:convert';
import '../models/sahabat_stream_event.dart';

class SseFrame {
  const SseFrame({required this.event, required this.data, this.id});
  final String event;
  final String data;
  final String? id;
}

/// Chunk-safe SSE parser. utf8.decoder preserves split multibyte characters;
/// LineSplitter accepts both CRLF and LF and the final unterminated line is flushed.
class SahabatSseParser {
  static Stream<SahabatStreamEvent> parse(Stream<List<int>> bytes) async* {
    var eventName = 'message';
    var id = '';
    final data = <String>[];
    var terminal = false;
    await for (final line in utf8.decoder.bind(bytes).transform(const LineSplitter())) {
      if (terminal) break;
      if (line.isEmpty) {
        if (data.isNotEmpty) {
          final raw = data.join('\n');
          final decoded = _decode(raw);
          final event = decoded == null
              ? UnknownStreamEvent(eventName, {'raw': raw, if (id.isNotEmpty) 'id': id})
              : SahabatStreamEvent.fromMap({...decoded, 'type': decoded['type'] ?? eventName});
          yield event;
          terminal = event is TerminalStreamEvent;
        } else if (eventName == 'heartbeat') {
          yield const HeartbeatEvent();
        }
        eventName = 'message';
        data.clear();
        continue;
      }
      if (line.startsWith(':')) {
        yield const HeartbeatEvent();
      } else if (line.startsWith('event:')) {
        eventName = line.substring(6).trim();
      } else if (line.startsWith('id:')) {
        id = line.substring(3).trim();
      } else if (line.startsWith('data:')) {
        final value = line.substring(5);
        data.add(value.startsWith(' ') ? value.substring(1) : value);
      }
    }
    if (!terminal && data.isNotEmpty) {
      final raw = data.join('\n');
      final decoded = _decode(raw);
      if (decoded != null) {
        yield SahabatStreamEvent.fromMap({...decoded, 'type': decoded['type'] ?? eventName});
      }
    }
  }

  static Map<String, dynamic>? _decode(String raw) {
    try {
      final value = jsonDecode(raw);
      return value is Map ? Map<String, dynamic>.from(value) : null;
    } catch (_) {
      return null;
    }
  }
}
