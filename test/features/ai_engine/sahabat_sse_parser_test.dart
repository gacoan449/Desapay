import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:desapay/features/ai_engine/models/sahabat_stream_event.dart';
import 'package:desapay/features/ai_engine/streaming/sahabat_sse_parser.dart';

void main() {
  test('parses split UTF-8 and CRLF/LF boundaries', () async {
    final bytes = utf8.encode('event: text_delta\r\ndata: {"text":"Selamat pagi 👋"}\r\n\r\nevent: done\ndata: {}\n\n');
    final split = bytes.indexOf(0xF0) + 2;
    final chunks = [bytes.sublist(0, split), bytes.sublist(split)];
    final events = await SahabatSseParser.parse(Stream.fromIterable(chunks)).toList();
    expect(events.first, isA<TextDeltaEvent>());
    expect((events.first as TextDeltaEvent).text, 'Selamat pagi 👋');
    expect(events.last, isA<TerminalStreamEvent>());
  });

  test('flushes final event without trailing newline and stops at terminal', () async {
    final bytes = utf8.encode('event: done\ndata: {}\n\nevent: text_delta\ndata: {"text":"ignored"}');
    final events = await SahabatSseParser.parse(Stream.value(bytes)).toList();
    expect(events, hasLength(1));
    expect(events.single, isA<TerminalStreamEvent>());
  });

  test('frame id and sequence are exposed for retry de-duplication', () async {
    final events = await SahabatSseParser.parse(Stream.value(utf8.encode(
      'id: chunk-7\\nevent: text_delta\\ndata: {"delta":"Halo","seq":7}\\n\\n',
    ))).toList();
    final delta = events.single as TextDeltaEvent;
    expect(delta.eventId, 'chunk-7');
    expect(delta.seq, 7);
    expect(delta.isSnapshot, isFalse);
  });

  test('snapshot marker is preserved from the event payload', () {
    final event = SahabatStreamEvent.fromMap({
      'type': 'text_delta',
      'delta': 'Halo semuanya',
      'seq': '8',
      'replace': true,
    }) as TextDeltaEvent;
    expect(event.seq, 8);
    expect(event.isSnapshot, isTrue);
  });

  test('heartbeat comments are surfaced', () async {
    final events = await SahabatSseParser.parse(Stream.value(utf8.encode(': keepalive\n\n'))).toList();
    expect(events.whereType<HeartbeatEvent>(), isNotEmpty);
  });
}
