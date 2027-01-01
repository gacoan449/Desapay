import 'package:flutter/foundation.dart';

@immutable
sealed class SahabatStreamEvent {
  const SahabatStreamEvent();
  factory SahabatStreamEvent.fromMap(Map<String, dynamic> map) {
    final type = (map['type'] ?? map['event'] ?? '').toString();
    final data = Map<String, dynamic>.unmodifiable(map);
    return switch (type) {
      'text_delta' || 'token' || 'delta' => TextDeltaEvent((map['delta'] ?? map['text'] ?? '').toString()),
      'run' || 'status' => StructuredStreamEvent(type, data),
      'tool_step' || 'tool_start' => ToolStreamEvent(type, data),
      'tool_status' => ToolStreamEvent(type, data),
      'tool_result' => ToolStreamEvent(type, data),
      'reasoning_summary' || 'thought_summary' => ReasoningSummaryEvent((map['summary'] ?? map['text'] ?? '').toString()),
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
class TextDeltaEvent extends SahabatStreamEvent {
  const TextDeltaEvent(this.text); final String text;
}
class ToolStreamEvent extends SahabatStreamEvent {
  const ToolStreamEvent(this.kind, this.data); final String kind; final Map<String, dynamic> data;
}
class ReasoningSummaryEvent extends SahabatStreamEvent {
  const ReasoningSummaryEvent(this.summary); final String summary;
}
class SourceStreamEvent extends SahabatStreamEvent {
  const SourceStreamEvent(this.data); final Map<String, dynamic> data;
}
class StructuredStreamEvent extends SahabatStreamEvent {
  const StructuredStreamEvent(this.kind, this.data); final String kind; final Map<String, dynamic> data;
}
class HeartbeatEvent extends SahabatStreamEvent { const HeartbeatEvent(); }
class TerminalStreamEvent extends SahabatStreamEvent {
  const TerminalStreamEvent._(this.isError, this.data);
  factory TerminalStreamEvent.done(Map<String, dynamic> data) => TerminalStreamEvent._(false, data);
  factory TerminalStreamEvent.error(Map<String, dynamic> data) => TerminalStreamEvent._(true, data);
  final bool isError; final Map<String, dynamic> data;
}
class UnknownStreamEvent extends SahabatStreamEvent {
  const UnknownStreamEvent(this.kind, this.data); final String kind; final Map<String, dynamic> data;
}
