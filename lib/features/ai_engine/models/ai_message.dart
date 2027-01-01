import 'package:flutter/foundation.dart';

enum AiMessageRole { user, assistant, system }

@immutable
class AiPart {
  const AiPart({required this.type, this.id = '', this.data = const <String, Object?>{}});
  final String type;
  final String id;
  final Map<String, Object?> data;

  AiPart copyWith({String? type, String? id, Map<String, Object?>? data}) =>
      AiPart(type: type ?? this.type, id: id ?? this.id,
        data: Map<String, Object?>.unmodifiable(data ?? this.data));

  factory AiPart.fromJson(Map<String, dynamic> json) => AiPart(
    type: (json['type'] ?? 'unknown').toString(),
    id: (json['id'] ?? '').toString(),
    data: Map<String, Object?>.unmodifiable(
      (json['data'] is Map ? Map<String, Object?>.from(json['data'] as Map) : <String, Object?>{})),
  );

  Map<String, Object?> toJson() => {'type': type, 'id': id, 'data': data};
}

@immutable
class AiMessage {
  AiMessage({required this.id, required this.role, this.content = '',
    List<AiPart> parts = const [], this.status = 'complete', this.runId})
      : parts = List<AiPart>.unmodifiable(parts);
  final String id;
  final AiMessageRole role;
  final String content;
  final List<AiPart> parts;
  final String status;
  final String? runId;

  AiMessage copyWith({String? content, List<AiPart>? parts, String? status,
    String? runId, bool clearRunId = false}) => AiMessage(
      id: id, role: role, content: content ?? this.content, parts: parts ?? this.parts,
      status: status ?? this.status, runId: clearRunId ? null : (runId ?? this.runId));

  factory AiMessage.fromJson(Map<String, dynamic> json) => AiMessage(
    id: (json['id'] ?? '').toString(),
    role: AiMessageRole.values.firstWhere((v) => v.name == json['role'], orElse: () => AiMessageRole.assistant),
    content: (json['content'] ?? '').toString(),
    parts: (json['parts'] is List ? (json['parts'] as List).whereType<Map>()
      .map((v) => AiPart.fromJson(Map<String, dynamic>.from(v))).toList() : <AiPart>[]),
    status: (json['status'] ?? 'complete').toString(),
    runId: json['run_id']?.toString());

  Map<String, Object?> toJson() => {'id': id, 'role': role.name, 'content': content,
    'parts': parts.map((p) => p.toJson()).toList(), 'status': status, 'run_id': runId};
}
