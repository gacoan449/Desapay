import 'package:flutter/foundation.dart';

@immutable
class SahabatMemoryItem {
  const SahabatMemoryItem({required this.id, required this.content, this.category = 'general',
    this.updatedAt, this.metadata = const <String, Object?>{}});
  final String id;
  final String content;
  final String category;
  final DateTime? updatedAt;
  final Map<String, Object?> metadata;

  factory SahabatMemoryItem.fromJson(Map<String, dynamic> json) => SahabatMemoryItem(
    id: (json['id'] ?? '').toString(), content: (json['content'] ?? '').toString(),
    category: (json['category'] ?? 'general').toString(),
    updatedAt: DateTime.tryParse((json['updated_at'] ?? '').toString()),
    metadata: Map<String, Object?>.unmodifiable(
      json['metadata'] is Map ? Map<String, Object?>.from(json['metadata'] as Map) : <String, Object?>{}));
  Map<String, Object?> toJson() => {'id': id, 'content': content, 'category': category,
    'updated_at': updatedAt?.toUtc().toIso8601String(), 'metadata': metadata};
}
