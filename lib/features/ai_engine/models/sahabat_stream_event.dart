import 'package:flutter/foundation.dart';

@immutable
sealed class SahabatStreamEvent {
  const SahabatStreamEvent();

  factory SahabatStreamEvent.fromMap(Map<String, dynamic> map) {
    final type = (map['type'] ?? map['event'] ?? '').toString();
    final data = Map<String, dynamic>.unmodifiable(map);
    return switch (type) {
      'text_delta' || 'token' || 'delta' || 'text_snapshot' =>
        TextDeltaEvent(
          (map['delta'] ?? map['text'] ?? map['content'] ?? '').toString(),
          seq: _asInt(map['seq']),
          eventId: _asString(map['eventId'] ?? map['event_id'] ?? map['id']),
          isSnapshot: type == 'text_snapshot' ||
              map['isSnapshot'] == true ||
              map['is_snapshot'] == true ||
              map['replace'] == true,
        ),
      'run' || 'status' => StructuredStreamEvent(type, data),
      'tool_step' || 'tool_start' => ToolStreamEvent(type, data),
      'tool_status' => ToolStreamEvent(type, data),
      'tool_result' => ToolStreamEvent(type, data),
      'reasoning_summary' || 'thought_summary' =>
        ReasoningSummaryEvent((map['summary'] ?? map['text'] ?? '').toString()),
      'source' => SourceStreamEvent(data),
      'artifact' => StructuredStreamEvent('artifact', data),
      'approval' => StructuredStreamEvent('approval', data),
      'usage' => StructuredStreamEvent('usage', data),
      'heartbeat' => const HeartbeatEvent(),
      'done' || 'complete' => TerminalStreamEvent.done(data),
      'error' => TerminalStreamEvent.error(data),
      _ => UnknownStreamEvent(type, data),
    };
  }
}

int? _asInt(Object? value) {
  if (value is num) return value.toInt();
  return int.tryParse(value?.toString() ?? '');
}

String? _asString(Object? value) {
  final text = value?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

class TextDeltaEvent extends SahabatStreamEvent {
  const TextDeltaEvent(
    this.text, {
    this.seq,
    this.eventId,
    this.isSnapshot = false,
  });

  final String text;
  final int? seq;
  final String? eventId;
  final bool isSnapshot;
}

class ToolStreamEvent extends SahabatStreamEvent {
  const ToolStreamEvent(this.kind, this.data);
  final String kind;
  final Map<String, dynamic> data;
}

class ReasoningSummaryEvent extends SahabatStreamEvent {
  const ReasoningSummaryEvent(this.summary);
  final String summary;
}

class SourceStreamEvent extends SahabatStreamEvent {
  const SourceStreamEvent(this.data);
  final Map<String, dynamic> data;
}

class StructuredStreamEvent extends SahabatStreamEvent {
  const StructuredStreamEvent(this.kind, this.data);
  final String kind;
  final Map<String, dynamic> data;
}

class HeartbeatEvent extends SahabatStreamEvent {
  const HeartbeatEvent();
}

class TerminalStreamEvent extends SahabatStreamEvent {
  const TerminalStreamEvent._(this.isError, this.data);

  factory TerminalStreamEvent.done(Map<String, dynamic> data) =>
      TerminalStreamEvent._(false, data);

  factory TerminalStreamEvent.error(Map<String, dynamic> data) =>
      TerminalStreamEvent._(true, data);

  final bool isError;
  final Map<String, dynamic> data;
}

class UnknownStreamEvent extends SahabatStreamEvent {
  const UnknownStreamEvent(this.kind, this.data);
  final String kind;
  final Map<String, dynamic> data;
}
