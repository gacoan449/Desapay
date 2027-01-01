import 'package:flutter/foundation.dart';
import 'ai_message.dart';

@immutable
class AiConversation {
  AiConversation({required this.id, required this.title, required this.updatedAt,
    List<AiMessage> messages = const [], this.parentConversationId, this.branchFromMessageId,
    this.active = false})
      : messages = List<AiMessage>.unmodifiable(messages);
  final String id;
  final String title;
  final DateTime updatedAt;
  final List<AiMessage> messages;
  final String? parentConversationId;
  final String? branchFromMessageId;
  final bool active;

  AiConversation copyWith({String? title, DateTime? updatedAt, List<AiMessage>? messages,
    String? parentConversationId, String? branchFromMessageId, bool? active}) =>
    AiConversation(id: id, title: title ?? this.title, updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages, parentConversationId: parentConversationId ?? this.parentConversationId,
      branchFromMessageId: branchFromMessageId ?? this.branchFromMessageId, active: active ?? this.active);
}
